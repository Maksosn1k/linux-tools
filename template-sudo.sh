#!/bin/bash

# Смотрим есть ли sudo
echo "Проверка скрипта"
if ! command -v sudo >/dev/null 2>&1; then
    echo "sudo не найден пытаюсь установить"
    apt install sudo -y
               # Дополнительная проверка
        if ! command -v sudo >/dev/null 2>&1; then
            echo "Произошла ошибка при поптыке установить sudo" >&2
            echo "Завершение скрипта"
            exit 1
        fi
    echo "sudo установлен"
else
    apt update
    echo "Тест завершен все работает!"
fi