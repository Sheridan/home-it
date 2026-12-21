#!/bin/bash

{{ script.command }} 1>{{ node_exporter.textfile_dir }}/{{ script.name }}.prom
