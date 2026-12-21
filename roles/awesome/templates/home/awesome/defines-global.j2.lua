require("defines")
monitors_count = {{ xorg.options.init_order.monitors | length }}

font = {
  regular = {
    name = "{{ xorg.fonts.regular.name }}",
    size = {{ xorg.fonts.regular.size }}
  },
  small = {
    name = "{{ xorg.fonts.small.name }}",
    size = {{ xorg.fonts.small.size }}
  },
  mono = {
    name = "{{ xorg.fonts.mono.name }}",
    size = {{ xorg.fonts.mono.size }}
  }
}
