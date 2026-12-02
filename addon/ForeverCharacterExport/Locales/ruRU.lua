local _, Addon = ...

Addon:RegisterLocale("ruRU", {
    ["title.last_diag"] = "Исходные данные диагностики (предыдущий снимок)",
    ["locale.label"] = "Язык интерфейса: %s",
    ["locale.auto"] = "Язык игры",
    ["tooltip.locale"] = "Язык интерфейса аддона меняется сразу."
        .. " Чтобы сменить язык WoW, выберите язык текста в Battle.net и перезапустите игру."
        .. " Текст отчёта приводится на английском, а названия берутся из игры.",
    ["slash.locale_invalid"] = "Неизвестный код языка. Введите /fce locale, чтобы увидеть доступные языки.",
    ["ui.result_size"] = "Строк: %d   Символов: %d",
    ["tooltip.preset_compact"] = "Включает основные разделы и сводку по сумкам."
        .. " Остальные разделы можно включить.",
    ["settings_scope.account"] = "Настройки аккаунта",
    ["settings_scope.character"] = "Этот персонаж",
    ["tooltip.settings_scope_account"] = "Изменить общие настройки, которые наследуют персонажи.",
    ["tooltip.settings_scope_character"] = "Изменить настройки этого персонажа. Сброс возвращает настройки аккаунта.",
    ["preset.compact"] = "Краткий",
    ["preset.standard"] = "Стандарт",
    ["preset.full"] = "Полный",
    ["btn.inherit"] = "По умолчан.",
    ["filter.relevant"] = "Подходящие",
    ["filter.all"] = "Все",
    ["scope.summary"] = "Краткие сведения",
    ["scope.filtered"] = "Подходящие категории наследия",
    ["scope.trimmed"] = "Обрезано по лимиту",
    ["scope.label"] = "Охват: %s",
    ["tooltip.preset"] = "Применить профиль к выбранной области.",
    ["tooltip.inherit"] = "Сбросить настройки этого раздела в выбранной области.",
    ["tooltip.legacy_filter"] = "Выбрать подходящие или все категории испытаний наследия.",
    ["addon.title"] = "Forever Character Export",
    ["addon.version"] = "v%s",
    ["btn.open_settings"] = "Открыть настройки экспорта",
    ["binding.toggle_window"] = "Показать или скрыть окно экспорта",
    ["binding.export_now"] = "Экспортировать сейчас",

    ["tab.result"] = "Результаты",
    ["tab.settings"] = "Настройки",
    ["btn.close"] = "X",
    ["btn.export"] = "Экспорт",
    ["btn.select"] = "Выделить",
    ["btn.all_off"] = "Выкл. всё",
    ["btn.all_on"] = "Вкл. всё",
    ["btn.summary"] = "Сводка",
    ["btn.full"] = "Подробно",
    ["btn.reagents"] = "Реагенты",
    ["btn.recipe_count"] = "%d",
    ["btn.raw"] = "Диагностика",
    ["btn.last"] = "Последний отчёт",
    ["btn.played"] = "Время игры",
    ["btn.hide_launcher"] = "Скрыть кнопку",
    ["btn.show_launcher"] = "Показать кнопку",

    ["title.report"] = "Результаты экспорта",
    ["title.diag"] = "Необработанные данные диагностики",
    ["title.last"] = "Последний отчёт (предыдущий снимок)",
    ["title.help"] = "Справка",

    ["section.character"] = "Персонаж",
    ["section.equipment"] = "Экипировка",
    ["section.bags"] = "Сумки",
    ["section.bank"] = "Банк",
    ["section.quests"] = "Задания",
    ["section.talents"] = "Таланты",
    ["section.spells"] = "Книга заклинаний",
    ["section.pet"] = "Питомец",
    ["section.actionbars"] = "Панели команд",
    ["section.skills"] = "Навыки",
    ["section.reputation"] = "Репутация",
    ["section.currency"] = "Валюта / Честь",
    ["section.auras"] = "Баффы / Дебаффы",
    ["section.flightpaths"] = "Маршруты полётов",
    ["section.addons"] = "Модификации",
    ["section.legacy"] = "Старинные награды",
    ["section.classstate"] = "Состояние класса",
    ["section.combatdetails"] = "Сведения о бое",
    ["section.professions"] = "Профессии",
    ["section.spelldetails"] = "Детали заклинаний",
    ["section.planning"] = "Планы (трен./КД/PvP)",

    ["status.ok"] = "Готово",
    ["status.off"] = "Выкл.",
    ["status.off_next"] = "Выкл. (при следующем экспорте)",
    ["status.on_next"] = "Вкл. (при следующем экспорте)",
    ["status.missing"] = "Нет статуса",
    ["status.pending"] = "Данные ещё не собраны",
    ["status.error"] = "Ошибка сбора данных",
    ["status.unsupported"] = "Не поддерживается",
    ["status.restricted"] = "Игра ограничила чтение данных",
    ["status.not_collected"] = "Данные не собраны",
    ["status.empty"] = "Пусто",
    ["status.partial.error"] = "Ошибка при сборе части данных",
    ["status.partial.unsupported"] = "Поддерживается частично",
    ["status.partial.restricted"] = "Игра ограничила чтение части данных",
    ["status.partial.not_collected"] = "Данные собраны частично",
    ["status.with_issue"] = "%s - %s",
    ["status.bank_live"] = "Данные банка считаны напрямую",
    ["status.bank_bad_snapshot"] = "Недействительный снимок банка",
    ["status.bank_snapshot"] = "Снимок банка (%s)",
    ["status.bank_no_tabs"] = "Нет доступных для чтения вкладок банка",
    ["status.bank_tabs_unread"] = "Вкладки банка не считаны",
    ["status.bank_save_incomplete"] = "Данные банка сохранены частично",
    ["status.bank_missing"] = "Данные банка не собраны",
    ["status.flight_bad_snapshot"] = "Недействительный снимок маршрутов полётов",
    ["status.flight_snapshot"] = "Снимок маршрутов полётов (%s)",
    ["status.flight_missing"] = "Маршруты полётов не собраны",
    ["status.recipe_save_error"] = "Ошибка сохранения рецептов",
    ["status.recipe_snapshot"] = "Снимок рецептов (%s)",
    ["status.recipe_missing"] = "Рецепты не собраны",
    ["status.recipe_no_professions"] = "Нет ремесленных профессий",
    ["status.recipe_no_snapshot"] = "Нет снимка рецептов",
    ["status.recipe_closed"] = "Окно профессии закрыто",
    ["status.recipe_conflict"] = "Несогласованное состояние окна профессии",
    ["status.recipe_none_shown"] = "Нет отображаемых рецептов",
    ["status.health_power_restricted"] =
        "Доступ к текущему здоровью и ресурсу ограничен",
    ["status.health_restricted"] = "Доступ к текущему здоровью ограничен",
    ["status.power_restricted"] = "Доступ к текущему ресурсу ограничен",
    ["status.played_snapshot"] = "Снимок времени игры",
    ["status.played_missing"] = "Время игры не получено (необязательно)",
    ["status.mana_primary_restricted"] =
        "Доступ к текущей мане ограничен (основной ресурс)",
    ["status.mana_restricted"] = "Доступ к текущей мане ограничен",
    ["status.trainer_missing"] = "Список у тренера не собран (необязательно)",
    ["status.spell_description_missing"] =
        "Некоторые описания заклинаний недоступны",

    ["age.unknown"] = "давность неизвестна",
    ["age.seconds"] = "%d с назад",
    ["age.minutes"] = "%d мин назад",
    ["age.hours"] = "%d ч назад",
    ["age.days"] = "%d дн. назад",

    ["action.bank"] = "Откройте банк и повторите экспорт.",
    ["action.flight"] =
        "Откройте карту у распорядителя полётов и повторите "
        .. "экспорт.",
    ["action.recipe_open"] =
        "Откройте окно профессии «%s» и повторите экспорт.",
    ["action.recipe_filter"] =
        "Сбросьте фильтры в окне профессии «%s» и повторите экспорт.",
    ["action.combined"] = "%s %s",

    ["reason.bank_snapshot"] =
        "При текущем сборе не удалось прочитать ни одной сумки "
        .. "банка.",
    ["reason.flight_snapshot"] =
        "Время сбора данных может различаться от карты к карте.",
    ["reason.recipe_no_saved_state"] =
        "В отчёте нет сохранённых данных об изученных рецептах.",
    ["reason.recipe_filtered"] =
        "Учитываются фильтры в выбранном окне профессии.",
    ["reason.current_value_restricted"] =
        "Игра ограничила доступ модификации к этому значению.",
    ["reason.played_snapshot"] = "Время игры взято из сохранённого снимка.",
    ["reason.played_request"] = "Запросите время игры командой /fce played или /played.",
    ["reason.mana_primary"] =
        "Мана - тот же основной ресурс, который указан в разделе "
        .. "«Персонаж».",
    ["reason.trainer_closed"] =
        "Список у тренера необязателен. Его можно прочитать, пока "
        .. "открыто окно тренера.",
    ["reason.spell_description_blank"] =
        "API вернул пустое описание. Оно может остаться пустым.",
    ["reason.spell_description_missing"] = "API не вернул описание заклинания.",
    ["reason.combined"] = "%s %s",
    ["reason.status_and_reason"] = "%s. %s",

    ["tooltip.all_on"] = "Включает все разделы в следующий экспорт.",
    ["tooltip.all_off"] = "Исключает все разделы из следующего экспорта.",
    ["tooltip.section_toggle"] =
        "Включает или исключает этот раздел при следующем экспорте.",
    ["tooltip.detail"] =
        "Выбор между сводкой и подробными данными для следующего "
        .. "экспорта.",
    ["tooltip.profession_detail"] =
        "Выбор между сводкой рецептов и списком с реагентами.",
    ["tooltip.recipe_count"] =
        "Задаёт предел числа рецептов для каждого открытого окна "
        .. "профессии (15, 50, 100 или 200).",
    ["tooltip.raw"] =
        "Выгружает большой объём необработанных данных Lua. Клиент "
        .. "может ненадолго зависнуть.",
    ["tooltip.last"] =
        "Использует последний снимок за сеанс без повторного сбора "
        .. "данных.",
    ["tooltip.played"] =
        "Введите /played в чате, чтобы включить время игры в следующий "
        .. "экспорт.",
    ["tooltip.minimap_click"] =
        "Выберите действие левой кнопки на мини-карте: открыть окно "
        .. "или сразу выполнить экспорт.",
    ["tooltip.minimap_visibility"] =
        "Откройте окно командой /fce или покажите либо скройте кнопку "
        .. "командой /fce button.",

    ["notice.title"] = "Действия для сбора данных (%d)",
    ["notice.item"] = "- %s",
    ["slash.help"] =
        "/fce - Открыть или закрыть окно\n"
        .. "/fce export - Выполнить экспорт (Ctrl+C для копирования)\n"
        .. "/fce help - Показать справку по командам\n"
        .. "/fce played - Запросить время игры (выводится в чат и входит в "
        .. "следующий экспорт)\n"
        .. "/fce diag - Выгрузить необработанные данные диагностики\n"
        .. "/fce last - Показать последний снимок за сеанс\n"
        .. "/fce button - Показать или скрыть кнопку на мини-карте\n"
        .. "/fce hide - Закрыть окно\n"
        .. "/fce locale - Открыть выбор языка интерфейса\n"
        .. "/fce locale auto - Использовать язык игры\n"
        .. "/fce locale <code> - Задать язык интерфейса (например, ruRU)\n"
        .. "\n"
        .. "Другие команды: /charexport, /fce all (экспорт), /fce window, /fce toggle",
    ["slash.played_unavailable"] =
        "Не удалось запросить время игры. Попробуйте /played.",
    ["slash.unknown"] =
        "Неизвестная команда. Введите /fce help, чтобы посмотреть список "
        .. "команд.",

    ["minimap.heading"] = "Мини-карта",
    ["minimap.click_window"] = "Левый щелчок: открыть/закрыть",
    ["minimap.click_export"] = "Левый щелчок: экспорт",
    ["minimap.left_window"] = "Левый щелчок: открыть или закрыть окно",
    ["minimap.left_export"] = "Левый щелчок: экспорт (Ctrl+C для копирования)",
    ["minimap.right_settings"] = "Правый щелчок: открыть настройки",
    ["minimap.drag"] = "Перетащите, чтобы переместить кнопку",

    ["ui.copy"] = "Копировать  Ctrl+C",
    ["ui.empty"] = "Нажмите «Экспорт», чтобы создать отчёт о персонаже.",
    ["ui.sections"] = "Разделы сбора данных",
    ["ui.recent_status"] = "Последний сбор",
    ["ui.detail_heading"] = "Детали / Рецепты",
    ["ui.report_tools"] = "Отчёты",
    ["ui.updated"] = "%s - Разделы %d/%d",
    ["ui.unknown_time"] = "Время неизвестно",
    ["ui.status_more"] = "%s ...",
    ["ui.no_snapshot"] =
        "За этот сеанс ещё нет снимков. Нажмите «Экспорт», чтобы "
        .. "собрать данные.",
})
