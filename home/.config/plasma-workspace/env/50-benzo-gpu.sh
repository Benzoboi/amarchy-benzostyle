# benzo: KDE Plasma renders on the same GPU as Omarchy (`benzo-gpu nvidia|intel`).
# With "nvidia" KWin draws on the RTX 3060 (the HDMI monitor is wired to it) and
# the laptop screen (Intel) gets a copy; without this KWin draws on the Intel
# GPU and copies every HDMI frame across, which flickers and stutters.
# The cards are picked by the uwsm env file Omarchy uses (by driver, because
# the card numbers change between boots).
. "$HOME/.config/uwsm/env.d/50-benzo-gpu"
if [ -n "$AQ_DRM_DEVICES" ]; then
  export KWIN_DRM_DEVICES="$AQ_DRM_DEVICES"
  unset AQ_DRM_DEVICES
fi
