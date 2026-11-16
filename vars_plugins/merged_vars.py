# -*- coding: utf-8 -*-
# merged_vars: плоское дерево переменных из host_vars, group_vars и role defaults.
#
# Правила слияния (детерминированные, приоритет по слоям как в Ansible):
#   role defaults  <  group_vars  <  host_vars
# - скаляр: перебивает источник с более высоким приоритетом;
# - dict: рекурсивное слияние (скаляры - по приоритету);
# - list: элементы более приоритетного источника идут первыми; dict-элементы
#   сопоставляются по первому общему ключу из MERGE_KEYS (name/mac/ifname),
#   при сопоставлении элемент low дополняется элементом high;
#   скалярные элементы - по точному значению (без дублей);
# - несовпадение типов (scalar vs dict/list): значение более приоритетного
#   источника замещает целиком + warning;
# - внутри слоя group_vars: группы по возрастанию имени, далее по алфавиту -
#   приоритетнее ('all' - базовый слой);
# - role defaults: роли в sorted(os.listdir('roles')), later-wins, warning на
#   пересечение одноименных ключей у разных ролей.
from __future__ import (absolute_import, division, print_function)
import copy
import os
from ansible.errors import AnsibleParserError
from ansible.module_utils._text import to_bytes
from ansible.plugins.vars import BaseVarsPlugin
from ansible.inventory.host import Host
from ansible.inventory.group import Group


__metaclass__ = type
FOUND = {}
DATA = {'group': {}, 'host': {}, 'roles': None}
VARIABLE_NAME = 'merged_vars'
MERGE_KEYS = ('name', 'mac', 'ifname')


class VarsModule(BaseVarsPlugin):

    def get_vars(self, loader, path, entities):
        super(VarsModule, self).get_vars(loader, path, entities)
        for entity in entities:
            self._check_entity(entity)
            self._display.vvv('Incoming entity to merge: %s (%s)' % (entity.get_name(), self._get_entity_type_name(entity)))
        data = {}
        if len(entities) == 1 and isinstance(entities[0], Host):
            entity = entities[0]
            layers = [self._get_roles_vars(loader)]
            for group in sorted(entity.get_groups(), key=lambda g: g.get_name()):
                self._display.vvvv('Host %s in group %s' % (entity.get_name(), group.get_name()))
                layers.append(self._get_entity_variables(group, loader))
            layers.append(self._get_entity_variables(entity, loader))
            for layer in layers:
                data = self._combine_dicts(data, layer)
        else:
            for entity in entities:
                data[entity.get_name()] = self._get_entity_variables(entity, loader)
        self._display.vvvv('Group all data: %s' % (self._cached_entity_vars('group', 'all'), ))
        return {VARIABLE_NAME: data}

    def _check_entity(self, entity):
        if isinstance(entity, (Host, Group)):
            return
        raise AnsibleParserError("Supplied entity must be Host or Group, got %s instead" % (type(entity)))

    def _get_entity_type_name(self, entity):
        if isinstance(entity, Host):
            return 'host'
        return 'group'

    def _get_entity_subdir(self, entity):
        return '%s_vars' % self._get_entity_type_name(entity)

    def _get_roles_vars(self, loader):
        if DATA['roles'] is None:
            merged = {}
            roles_path = os.path.realpath(os.path.join(self._basedir, 'roles'))
            if os.path.isdir(roles_path):
                key_owner = {}
                for roles_entry in sorted(os.listdir(roles_path)):
                    defaults_path = os.path.join(roles_path, roles_entry, 'defaults', 'main.yaml')
                    if os.path.isfile(defaults_path):
                        self._display.vvvv('Loading role defaults: %s' % defaults_path)
                        role_variables = loader.load_from_file(defaults_path, cache=False, unsafe=True)
                        if role_variables:
                            variables_dict = dict(role_variables)
                            for key in variables_dict:
                                if key in key_owner and key_owner[key] != roles_entry:
                                    self._display.warning(
                                        "merged_vars: role defaults key '%s' defined in both '%s' and '%s'; '%s' wins"
                                        % (key, key_owner[key], roles_entry, roles_entry))
                                key_owner[key] = roles_entry
                            merged = self._combine_dicts(merged, variables_dict)
            DATA['roles'] = merged
        return copy.deepcopy(DATA['roles'])

    def _cached_entity_vars(self, type_name, name):
        entry = DATA[type_name].get(name)
        return entry['vars'] if entry else {}

    def _find_files(self, entity, loader):
        found_files = []
        subdir = self._get_entity_subdir(entity)
        opath = os.path.realpath(os.path.join(self._basedir, subdir))
        key = '%s.%s' % (entity.name, opath)
        if key in FOUND:
            found_files = FOUND[key]
        else:
            b_opath = to_bytes(opath)
            # no need to do much if path does not exist for basedir
            if os.path.exists(b_opath):
                if os.path.isdir(b_opath):
                    self._display.vvv("\tprocessing dir %s" % opath)
                    found_files = loader.find_vars_files(opath, entity.name)
                    self._display.vvv("\tfound files: %s" % found_files)
                    FOUND[key] = found_files
                else:
                    self._display.warning(
                        "Found %s that is not a directory, skipping: %s" % (subdir, opath))
        return found_files

    def _files_signature(self, files):
        sig = []
        for found in files:
            try:
                st = os.stat(found)
                sig.append((found, st.st_mtime_ns, st.st_size))
            except OSError:
                sig.append((found, None, None))
        return tuple(sig)

    def _get_entity_variables(self, entity, loader):
        entity_type_name = self._get_entity_type_name(entity)
        name = entity.get_name()
        if entity.name.startswith(os.path.sep):  # avoid 'chroot' type inventory hostnames /path/to/chroot
            files = []
        else:
            files = self._find_files(entity, loader)
        signature = self._files_signature(files)
        entry = DATA[entity_type_name].get(name)
        if entry is not None and entry['sig'] == signature:
            return copy.deepcopy(entry['vars'])
        merged = {}
        for found in files:
            parsed = loader.load_from_file(found, cache=False, unsafe=True)
            if parsed:  # ignore empty files; later file (lexicographic) wins
                merged = self._combine_dicts(merged, dict(parsed))
        DATA[entity_type_name][name] = {'sig': signature, 'vars': merged}
        return copy.deepcopy(merged)

    def _combine_dicts(self, low, high):
        # low - накопленный результат (менее приоритетный), high - источник выше по приоритету
        if not high:
            return low
        if not low:
            return high
        for key in high:
            value = high[key]
            if key in low:
                current = low[key]
                if isinstance(current, dict) and isinstance(value, dict):
                    low[key] = self._combine_dicts(current, value)
                elif isinstance(current, list) and isinstance(value, list):
                    low[key] = self._combine_lists(current, value)
                elif not isinstance(current, (dict, list)) and not isinstance(value, (dict, list)):
                    low[key] = value
                else:
                    self._display.warning(
                        "merged_vars: type conflict on key '%s' (%s overridden by %s), value replaced"
                        % (key, type(current).__name__, type(value).__name__))
                    low[key] = value
            else:
                low[key] = value
        return low

    def _find_match_index(self, elements, element):
        for idx, candidate in enumerate(elements):
            if isinstance(element, dict) and isinstance(candidate, dict):
                matched = False
                for merge_key in MERGE_KEYS:
                    if merge_key in element and merge_key in candidate \
                            and element[merge_key] == candidate[merge_key]:
                        matched = True
                        break
                if matched or element == candidate:
                    return idx
            elif element == candidate:
                return idx
        return None

    def _combine_lists(self, low, high):
        # элементы high (приоритетнее) идут первыми; дополнения low дописываются
        result = list(high)
        for element in low:
            idx = self._find_match_index(result, element)
            if idx is None:
                result.append(element)
            else:
                if isinstance(element, dict) and isinstance(result[idx], dict):
                    result[idx] = self._combine_dicts(element, result[idx])
                # scalars/equal: high element already in place
        return result
