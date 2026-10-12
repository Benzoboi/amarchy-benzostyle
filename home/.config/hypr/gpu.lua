-- Hybrid laptop (Intel iGPU + NVIDIA RTX 3060): Hyprland and the browsers render
-- on the Intel GPU, so hardware video decoding must use the Intel VA-API driver.
-- Omarchy's NVIDIA defaults set LIBVA_DRIVER_NAME=nvidia, which made YouTube
-- freeze and pages go transparent in Brave.
-- When the RTX 3060 runs the whole desktop (benzo-gpu nvidia, see
-- ~/.config/uwsm/env.d/50-benzo-gpu) video apps decode on it too. (Brave decodes
-- in software either way, see brave-flags.conf.)
if os.getenv("BENZO_NVIDIA_PRIMARY") == "1" then
  hl.env("LIBVA_DRIVER_NAME", "nvidia")
else
  hl.env("LIBVA_DRIVER_NAME", "iHD")
end
