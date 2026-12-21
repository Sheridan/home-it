# system/dist-difference Specification

## Purpose

TBD ... Update Purpose after archive

## Requirements

### Requirement: Единый источник dist_difference

Переменная `dist_difference` SHALL объявляться ровно один раз — в
`group_vars/all/dist_difference.yaml`; ни одна роль SHALL NOT дублировать
top-level ключ `dist_difference` в своих `defaults` (иначе effective-значение
для кросс-ролевых читателей зависит от порядка ролей и `import_role`).
Структура: `dist_difference.nginx.user` и
`dist_difference.node_exporter.{user,binary_path}`, map по дистрибутиву.

#### Scenario: Кросс-ролевой читатель

- **WHEN** роль, не объявляющая `dist_difference`,
  читает `dist_difference.nginx.user[ansible_distribution]`
- **THEN** значение резолвится из единого источника независимо от порядка ролей
  и импортов в плейбуке

#### Scenario: Владелец роли

- **WHEN** роль-владелец под-ключа (nginx → `.nginx`, node_exporter →
  `.node_exporter`) читает своё значение
- **THEN** оно совпадает со значением из единого источника (ролевые defaults
  ключ не дублируют)

#### Scenario: Регрессия против дублирования

- **WHEN** кто-то снова добавляет `dist_difference` в defaults любой роли
- **THEN** тест `tests/test_vars_layout.py` падает (ключ объявлен более чем в
  одном файле / найден в defaults роли)