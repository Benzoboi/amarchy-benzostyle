-- Hybrid laptop (Intel iGPU + NVIDIA RTX 3060): Hyprland and the browsers render
-- on the Intel GPU, so hardware video decoding must use the Intel VA-API driver.
-- Omarchy's NVIDIA defaults set LIBVA_DRIVER_NAME=nvidia, which made YouTube
-- freeze and pages go transparent in Brave.
hl.env("LIBVA_DRIVER_NAME", "iHD")
