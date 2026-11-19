function is_process_running(process_name)
  local cmd = string.format("pgrep -x %q", process_name)
  local handle = io.popen(cmd)

  if handle then
    local result = handle:read("*a")
    handle:close()
    return result ~= ""
  end

  return false
end
