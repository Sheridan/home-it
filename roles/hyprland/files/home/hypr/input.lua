-- input.lua

-- ==========================================
-- Общие настройки ввода (клавиатура и мышь)
-- ==========================================
hl.config({
  input = {
    numlock_by_default = true,
    kb_layout = "us,ru",
    -- Исправлено: для двух раскладок нужно два варианта.
    -- Запятая в начале означает стандартный вариант для первой раскладки (us).
    kb_variant = ",winkeys",
    kb_options = "grp:caps_toggle,grp_led:scroll,terminate:ctrl_alt_bksp,compose:menu,keypad:pointerkeys",
    follow_mouse = 1,
  }
})

-- ==========================================
-- Настройки для конкретного устройства (Kensington Orbit)
-- ==========================================
-- В новом синтаксисе для per-device настроек используется hl.device()
hl.device({
  name = "kensington-usb/ps2-orbit",
  sensitivity = -0.96,
  accel_profile = "flat",
})

-- Подключение файла с настройками курсора
dofile(conf_root .. "/cursor.lua")
