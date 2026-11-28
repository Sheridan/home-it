function is_process_running(process_name)
  -- без -x: comm обрезается 15 символами, pgrep -x не матчит длинные имена
  local cmd = string.format("pgrep %q", process_name)
  local handle = io.popen(cmd)

  if handle then
    local result = handle:read("*a")
    handle:close()
    return result ~= ""
  end

  return false
end
