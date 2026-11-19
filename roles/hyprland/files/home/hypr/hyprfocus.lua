-- hyprfocus.lua

-- ==========================================
-- Кривые Безье для анимаций
-- ==========================================
hl.bezier("bezIn", 0.5, 0.0, 1.0, 0.5)
hl.bezier("bezOut", 0.0, 0.5, 0.5, 1.0)
hl.bezier("overshot", 0.05, 0.9, 0.1, 1.05)
hl.bezier("smoothOut", 0.36, 0, 0.66, -0.56)
hl.bezier("smoothIn", 0.25, 1, 0.5, 1)
hl.bezier("realsmooth", 0.28, 0.29, 0.69, 1.08)
hl.bezier("easeInOutBack", 0.68, -0.6, 0.32, 1.6)

-- ==========================================
-- Настройки плагина hyprfocus
-- ==========================================
hl.config({
  plugin = {
    hyprfocus = {
      enabled = true,
      animate_floating = true,
      animate_workspacechange = true,
      focus_animation = "shrink",

      -- Настройки flash-анимации
      flash = {
        flash_opacity = 0.7,
        in_bezier = "bezIn",
        in_speed = 0.5,
        out_bezier = "bezOut",
        out_speed = 3,
      },

      -- Настройки shrink-анимации
      shrink = {
        shrink_percentage = 0.99,
        in_bezier = "easeInOutBack",
        in_speed = 1.5,
        out_bezier = "easeInOutBack",
        out_speed = 3,
      },
    }
  }
})
