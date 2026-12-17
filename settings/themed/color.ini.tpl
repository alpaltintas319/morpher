# Morpher User Template: Spicetify color.ini
#
# Renders to ~/.local/state/morpher/current/theme/color.ini on every theme
# change. Consumed by ~/.config/morpher/settings/hooks/theme-set, which copies it into
# ~/.config/spicetify/Themes/MorpherAuto/color.ini and reapplies Spicetify.
#
# Spicetify's ini format wants hex without the "#" prefix, hence _strip.
#
# Key set matches the "text" theme (github.com/darkthemer, spicetify-themes)
# whose user.css lives at ~/.config/spicetify/Themes/MorpherAuto/user.css.
# Keep these two in sync: if you change one theme's variable names, update
# the other side of the mapping too.

[Base]
accent             = {{ accent_strip }}
accent-active      = {{ accent_strip }}
accent-inactive    = {{ background_strip }}
banner             = {{ accent_strip }}
border-active      = {{ accent_strip }}
border-inactive    = {{ selection_strip }}
header             = {{ muted_strip }}
highlight          = {{ selection_strip }}
main               = {{ background_strip }}
notification       = {{ blue_strip }}
notification-error = {{ red_strip }}
subtext            = {{ muted_strip }}
text               = {{ foreground_strip }}
