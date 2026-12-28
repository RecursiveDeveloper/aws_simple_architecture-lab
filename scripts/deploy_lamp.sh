#!/bin/bash

echo -e "\nSTAGE 1: [Init]\n"
./install_resources.sh

echo -e "\nSTAGE 2: [Build]\n"
./config_static_files.sh

. ./config_mariadb.sh; import_sql_script
. ./config_mariadb.sh; replace_passwords

echo -e "\nSTAGE 3: [Deploy]\n"
systemctl reload apache2
