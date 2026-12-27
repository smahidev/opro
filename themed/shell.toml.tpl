# Opro global shell template.
# Provides frosted glass surfaces, crisp hairline borders, airy spacing, and
# legible tooltips across every Omarchy theme when installed to
# ~/.config/omarchy/themed/shell.toml.tpl.

[bar]
background       = "{{ background }}"
background-alpha = 0.74
text             = "{{ foreground }}"
active           = "{{ accent }}"
scale-with-font  = true
size-horizontal  = 34
size-vertical    = 36
icon-size        = 14
icon-canvas      = 18
icon-slot        = 28
status-slot      = 28

[hyprland]
active-border            = "{{ shell_gradient hyprland_active_border accent }}"
active-border-foreground = "{{ shell_gradient hyprland_active_border foreground }}"

[controls]
normal-color        = "{{ foreground }}"
normal-fill-alpha   = 0.06
normal-border       = "{{ foreground }}"
normal-border-width = 1
normal-border-alpha = 0.14

hover-cursor-color        = "{{ foreground }}"
hover-cursor-fill-alpha   = 0.12
hover-cursor-border       = "{{ foreground }}"
hover-cursor-border-width = 1
hover-cursor-border-alpha = 0.26

focus-color        = "{{ accent }}"
focus-fill-alpha   = 0.16
focus-border       = "{{ accent }}"
focus-border-width = 1
focus-border-alpha = 0.55

selected-color        = "{{ accent }}"
selected-fill-alpha   = 0.22
selected-border       = "{{ accent }}"
selected-border-width = 1
selected-border-alpha = 0.40

pressed-fill-alpha   = 0.26
selection-fill-alpha = 0.34

[spacing]
scale             = 1.08
scale-with-font   = true
control-gap       = 8
control-padding-x = 12
control-padding-y = 7
control-height    = 32
popup-row-height  = 34
row-gap           = 8
row-padding-x     = 14
panel-gap         = 14
panel-padding     = 18
popup-padding     = 14

[font]
base-size = 12

[popups]
background       = "{{ background }}"
background-alpha = 0.86
text             = "{{ foreground }}"
border           = "{{ foreground }}"
border-alpha     = 0.22
border-width     = 1

[tooltip]
background       = "{{ darker_background }}"
background-alpha = 0.96
text             = "{{ foreground }}"
border           = "{{ foreground }}"
border-alpha     = 0.24

[notifications]
background       = "{{ background }}"
background-alpha = 0.88
text             = "{{ foreground }}"
border           = "{{ foreground }}"
border-alpha     = 0.22
border-width     = 1
countdown        = "{{ accent }}"

[launcher]
background                = "{{ background }}"
background-alpha          = 0.88
text                      = "{{ foreground }}"
border                    = "{{ foreground }}"
border-alpha              = 0.22
scrim                     = "{{ darker_background }}"
scrim-alpha               = 0.45
selected-background       = "{{ accent }}"
selected-background-alpha = 0.20
selected-text             = "{{ foreground }}"
selected-border           = "{{ accent }}"
selected-border-alpha     = 0.44

[menu]
background                = "{{ background }}"
background-alpha          = 0.88
text                      = "{{ foreground }}"
border                    = "{{ foreground }}"
border-alpha              = 0.22
scrim                     = "{{ darker_background }}"
scrim-alpha               = 0.45
selected-background       = "{{ accent }}"
selected-background-alpha = 0.20
selected-text             = "{{ foreground }}"
selected-border           = "{{ accent }}"
selected-border-alpha     = 0.44

[polkit]
background       = "{{ background }}"
background-alpha = 0.91
text             = "{{ foreground }}"
text-error       = "{{ red }}"
border           = "{{ accent }}"
border-error     = "{{ red }}"
border-alpha     = 0.45
scrim            = "{{ darker_background }}"
scrim-alpha      = 0.55
accent           = "{{ accent }}"

[lock]
background       = "{{ background }}"
background-alpha = 0.74
text             = "{{ foreground }}"
placeholder      = "{{ mix foreground background 40% }}"
text-error       = "{{ red }}"
border           = "{{ foreground }}"
border-active    = "{{ accent }}"
border-error     = "{{ red }}"
border-alpha     = 0.35
selection        = "{{ accent }}"
selection-alpha  = 0.45

[image-picker]
text                    = "{{ foreground }}"
selected-border         = "{{ accent }}"
selected-border-alpha   = 1.0
unselected-border       = "{{ foreground }}"
unselected-border-alpha = 0.26
