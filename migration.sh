#!/usr/bin/env bash
# =============================================================================
# migrate.sh — Arch Linux → Ubuntu migration script (FRC/FTC/dev edition)
# Team 9442 | Aneesh Lingala
#
# RESUME LOGIC: On failure, the current step number is written to
#   ~/.migrate_checkpoint   Run the script again and it picks up where it left off.
#   To reset from the start: rm ~/.migrate_checkpoint
# =============================================================================

set -euo pipefail

# ── Colours ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

CHECKPOINT_FILE="$HOME/.migrate_checkpoint"
TMPDIR_MIGRATE="$HOME/.migrate_tmp"
mkdir -p "$TMPDIR_MIGRATE"

# ── Checkpoint helpers ────────────────────────────────────────────────────────
get_checkpoint() {
    if [[ -f "$CHECKPOINT_FILE" ]]; then
        cat "$CHECKPOINT_FILE"
    else
        echo "0"
    fi
}

set_checkpoint() {
    echo "$1" > "$CHECKPOINT_FILE"
}

clear_checkpoint() {
    rm -f "$CHECKPOINT_FILE"
}

CURRENT_STEP=$(get_checkpoint)

# ── Step runner ───────────────────────────────────────────────────────────────
# Usage: run_step <step_number> <description> <function_name>
run_step() {
    local step="$1"
    local desc="$2"
    local func="$3"

    if (( step <= CURRENT_STEP )); then
        echo -e "${YELLOW}[SKIP]${RESET} Step ${step}: ${desc} (already completed)"
        return 0
    fi

    echo -e "\n${CYAN}${BOLD}━━━ Step ${step}: ${desc} ━━━${RESET}"
    set_checkpoint "$step"   # mark that we are ATTEMPTING this step
    "$func"
    echo -e "${GREEN}[OK]${RESET} Step ${step} done."
    set_checkpoint "$step"   # mark that this step SUCCEEDED
}

# ── Failure trap ──────────────────────────────────────────────────────────────
trap_err() {
    local failed_step
    failed_step=$(get_checkpoint)
    echo -e "\n${RED}${BOLD}✗ Migration failed at step ${failed_step}.${RESET}"
    echo -e "${YELLOW}Fix the issue above, then re-run:  bash migrate.sh${RESET}"
    echo -e "To restart from scratch:           ${CYAN}rm ~/.migrate_checkpoint${RESET}\n"
}
trap trap_err ERR

# =============================================================================
# ── Step functions ────────────────────────────────────────────────────────────
# =============================================================================

step1_system_update() {
    sudo apt-get update -y
    sudo apt-get upgrade -y
    sudo apt-get install -y \
        curl wget gnupg ca-certificates apt-transport-https \
        software-properties-common lsb-release git nano less sudo \
        usbutils udev inxi screenfetch w3m dmidecode ntfs-3g \
        btrfs-progs efibootmgr wireless-tools wpasupplicant iwd \
        network-manager network-manager-gnome bridge-utils dnsmasq \
        openbsd-netcat ufw iptables xdotool xdg-utils
}

step2_multimedia_audio() {
    sudo apt-get install -y \
        pipewire pipewire-alsa pipewire-audio pipewire-jack \
        alsa-utils pavucontrol \
        calf-plugins swh-plugins lsp-plugins-lv2 zam-plugins \
        gstreamer1.0-pipewire \
        cups system-config-printer hplip
}

step3_virtualization() {
    sudo apt-get install -y \
        qemu-system qemu-utils qemu-kvm libvirt-daemon-system \
        libvirt-clients virt-manager bridge-utils
    sudo usermod -aG libvirt "$USER"
    sudo usermod -aG kvm "$USER"
    sudo systemctl enable --now libvirtd
}

step4_realtime_privileges() {
    # Create realtime group and add user (equivalent to realtime-privileges pkg)
    sudo groupadd -f realtime
    sudo usermod -aG realtime "$USER"
    sudo tee /etc/security/limits.d/99-realtime.conf > /dev/null <<'EOF'
@realtime   -  rtprio     99
@realtime   -  memlock    unlimited
@realtime   -  nice       -20
EOF
}

step5_java() {
    sudo apt-get install -y openjdk-17-jdk openjdk-21-jdk
    # JDK 25 is not in standard Ubuntu repos yet — install via SDKMAN or manual tarball
    # We install SDKMAN for JDK 25
    if [[ ! -d "$HOME/.sdkman" ]]; then
        curl -s "https://get.sdkman.io" | bash
    fi
    # Source sdkman so we can use sdk command in this session
    # (non-interactive install; actual use needs a new shell)
    echo -e "${YELLOW}[NOTE] JDK 25 requires SDKMAN (installed). After rebooting, run:${RESET}"
    echo -e "       source \"\$HOME/.sdkman/bin/sdkman-init.sh\""
    echo -e "       sdk install java 25-open"
}

step6_python_fish() {
    sudo apt-get install -y python3 python3-pip python3-venv fish
    # Set fish as default shell
    local fish_path
    fish_path=$(which fish)
    if ! grep -q "$fish_path" /etc/shells; then
        echo "$fish_path" | sudo tee -a /etc/shells
    fi
    sudo chsh -s "$fish_path" "$USER"
}

step7_build_tools() {
    sudo apt-get install -y \
        build-essential meson ninja-build cmake pkg-config \
        gobject-introspection libgirepository1.0-dev \
        sassc
}

step8_android_tools() {
    # android-tools (adb, fastboot) and platform-tools
    sudo apt-get install -y adb fastboot android-sdk-platform-tools

    # android-udev rules
    local rules_url="https://raw.githubusercontent.com/M0Rf30/android-udev-rules/main/51-android.rules"
    sudo wget -q "$rules_url" -O /etc/udev/rules.d/51-android.rules
    sudo chmod a+r /etc/udev/rules.d/51-android.rules
    sudo udevadm control --reload-rules
    sudo udevadm trigger
    sudo usermod -aG plugdev "$USER"
}

step9_android_studio() {
    # Via maarten-fonville PPA (most reliable apt method for Ubuntu)
    sudo add-apt-repository -y ppa:maarten-fonville/android-studio
    sudo apt-get update -y
    sudo apt-get install -y android-studio

    # 32-bit libs required by Android Studio
    sudo dpkg --add-architecture i386
    sudo apt-get update -y
    sudo apt-get install -y libc6:i386 libncurses5:i386 libstdc++6:i386 lib32z1 libbz2-1.0:i386
}

step10_google_chrome() {
    wget -q -O "$TMPDIR_MIGRATE/google-chrome.gpg" \
        https://dl.google.com/linux/linux_signing_key.pub
    gpg --dearmor < "$TMPDIR_MIGRATE/google-chrome.gpg" | \
        sudo tee /usr/share/keyrings/google-chrome.gpg > /dev/null
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/google-chrome.gpg] \
http://dl.google.com/linux/chrome/deb/ stable main" | \
        sudo tee /etc/apt/sources.list.d/google-chrome.list
    sudo apt-get update -y
    sudo apt-get install -y google-chrome-stable
}

step11_github_desktop() {
    wget -q -O "$TMPDIR_MIGRATE/mwt-desktop.gpg" \
        https://mirror.mwt.me/shiftkey-desktop/gpgkey
    gpg --dearmor < "$TMPDIR_MIGRATE/mwt-desktop.gpg" | \
        sudo tee /etc/apt/keyrings/mwt-desktop.gpg > /dev/null
    sudo sh -c 'echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/mwt-desktop.gpg] \
https://mirror.mwt.me/shiftkey-desktop/deb/ any main" \
> /etc/apt/sources.list.d/mwt-desktop.list'
    sudo apt-get update -y
    sudo apt-get install -y github-desktop
}

step12_discord() {
    wget -q -O "$TMPDIR_MIGRATE/discord.deb" \
        "https://discord.com/api/download?platform=linux&format=deb"
    sudo apt-get install -y "$TMPDIR_MIGRATE/discord.deb"
}

step13_zoom() {
    wget -q -O "$TMPDIR_MIGRATE/zoom_amd64.deb" \
        "https://zoom.us/client/latest/zoom_amd64.deb"
    sudo apt-get install -y "$TMPDIR_MIGRATE/zoom_amd64.deb"
}

step14_lutris() {
    sudo add-apt-repository -y ppa:lutris-team/lutris
    sudo apt-get update -y
    sudo apt-get install -y lutris wine wine32 wine64 winetricks
}

step15_vulkan_intel() {
    sudo apt-get install -y \
        mesa-vulkan-drivers vulkan-tools \
        intel-media-va-driver vainfo
}

step16_atril_screenfetch_vokoscreen() {
    # atril = document viewer (MATE), vokoscreen = screencast recorder
    sudo apt-get install -y atril screenfetch
    # vokoscreen renamed to vokoscreen-ng in newer Ubuntu repos
    if apt-cache show vokoscreen &>/dev/null; then
        sudo apt-get install -y vokoscreen
    elif apt-cache show vokoscreen-ng &>/dev/null; then
        sudo apt-get install -y vokoscreen-ng
    else
        # Fall back to flatpak
        sudo apt-get install -y flatpak
        sudo flatpak remote-add --if-not-exists flathub \
            https://flathub.org/repo/flathub.flatpakrepo
        flatpak install -y flathub com.github.vkohaupt.vokoscreen
    fi
}

step17_tilix() {
    # tilix-git in Arch → tilix in Ubuntu repos (stable release)
    sudo wget https://prism-launcher-for-debian.github.io/repo/prismlauncher.gpg -O /usr/share/keyrings/prismlauncher-archive-keyring.gpg
    echo "deb [signed-by=/usr/share/keyrings/prismlauncher-archive-keyring.gpg] https://prism-launcher-for-debian.github.io/repo $(. /etc/os-release; echo "${UBUNTU_CODENAME:-${DEBIAN_CODENAME:-${VERSION_CODENAME}}}") main" | sudo tee /etc/apt/sources.list.d/prismlauncher.list
    sudo apt update
    sudo apt install prismlauncher
    sudo wget https://cdn.fastly.steamstatic.com/client/installer/steam.deb
    sudo apt install ./steam.deb -y
}

step18_kcalc_blueman() {
    sudo apt-get install -y blueman
}

step19_dmg2img() {
    sudo apt-get install -y dmg2img
}

step20_choreo() {
    local choreo_url="https://github.com/SleipnirGroup/Choreo/releases/download/v2026.0.3/Choreo-v2026.0.3-Linux-x86_64.deb"
    wget -q -O "$TMPDIR_MIGRATE/choreo.deb" "$choreo_url"
    sudo apt-get install -y "$TMPDIR_MIGRATE/choreo.deb"
}

step21_pathplanner() {
    wget https://github.com/mjansen4857/pathplanner/releases/download/v2026.1.2/PathPlanner-Linux-v2026.1.2.zip
    sudo unzip PathPlanner-Linux-v2026.1.2.zip
    mkdir ~/PathPlanner
    sudo cp -r data/ lib/ pathplanner ~/PathPlanner
    
    # Create .desktop launcher
    cat > "$HOME/.local/share/applications/PathPlanner.desktop" <<EOF
[Desktop Entry]
Name=PathPlannerpapa
Exec=$HOME/PathPlanner/pathplanner
Icon=application-x-executable
Type=Application
Categories=Development;
EOF
    echo -e "${YELLOW}[NOTE] PathPlanner installed as Binary"
}

step22_wpilib_2026() {
    local wpilib_url="https://packages.wpilib.workers.dev/installer/v2026.2.1/Linux/WPILib_Linux-2026.2.1.tar.gz"
    local wpilib_tar="$TMPDIR_MIGRATE/WPILib_Linux-2026.2.1.tar.gz"

    echo "Downloading WPILib 2026.2.1 installer (~500 MB)..."
    wget --progress=bar:force -O "$wpilib_tar" "$wpilib_url"

    echo "Extracting WPILib installer..."
    mkdir -p "$TMPDIR_MIGRATE/wpilib"
    tar -xzf "$wpilib_tar" -C "$TMPDIR_MIGRATE/wpilib"

    # The tarball contains a WPILibInstaller binary
    local installer
    installer=$(find "$TMPDIR_MIGRATE/wpilib" -name "WPILibInstaller" -type f | head -n1)
    if [[ -z "$installer" ]]; then
        echo -e "${RED}Could not find WPILibInstaller binary in tarball!${RESET}"
        exit 1
    fi
    chmod +x "$installer"

    echo -e "${YELLOW}Launching WPILib installer GUI — follow the on-screen steps.${RESET}"
    echo -e "${YELLOW}Select 'Install for this User' and install all components.${RESET}"
    "$installer"
}

step23_snap_flatpak_setup() {
    # Ensure snapd is running (it is by default on Ubuntu)
    if ! command -v snap &>/dev/null; then
        sudo apt-get install -y snapd
        sudo systemctl enable --now snapd
        sudo systemctl enable --now snapd.socket
    fi
    # Ensure flatpak is available as fallback
    sudo apt-get install -y flatpak gnome-software-plugin-flatpak
    sudo flatpak remote-add --if-not-exists flathub \
        https://flathub.org/repo/flathub.flatpakrepo
}

step24_font_misc() {
    sudo apt-get install -y \
        fonts-noto fonts-liberation fonts-firacode
}

step25_cleanup() {
    sudo apt-get autoremove -y
    sudo apt-get autoclean -y
    rm -rf "$TMPDIR_MIGRATE"
    clear_checkpoint
    echo -e "\n${GREEN}${BOLD}✔ Migration complete!${RESET}"
    echo -e "${YELLOW}Please reboot to apply group memberships (libvirt, kvm, realtime, plugdev).${RESET}"
    echo -e "${YELLOW}After reboot, run:  source \"\$HOME/.sdkman/bin/sdkman-init.sh\" && sdk install java 25-open${RESET}"
}

# =============================================================================
# ── Main ──────────────────────────────────────────────────────────────────────
# =============================================================================

echo -e "\n${BOLD}${CYAN}"
echo "╔══════════════════════════════════════════════════════╗"
echo "║        Arch → Ubuntu Migration  ·  Team 9442         ║"
echo "╚══════════════════════════════════════════════════════╝"
echo -e "${RESET}"

if (( CURRENT_STEP > 0 )); then
    echo -e "${YELLOW}Resuming from step ${CURRENT_STEP} (last completed step).${RESET}"
fi

run_step  1  "System update + base packages"        step1_system_update
run_step  2  "Multimedia, audio & printing"          step2_multimedia_audio
run_step  3  "Virtualization (QEMU/KVM/libvirt)"     step3_virtualization
run_step  4  "Realtime privileges"                   step4_realtime_privileges
run_step  5  "Java (JDK 17, 21; SDKMAN for JDK 25)" step5_java
run_step  6  "Python 3 + fish shell"                 step6_python_fish
run_step  7  "Build tools (meson, cmake, sassc…)"    step7_build_tools
run_step  8  "Android SDK platform-tools + udev"     step8_android_tools
run_step  9  "Android Studio (PPA)"                  step9_android_studio
run_step 10  "Google Chrome"                         step10_google_chrome
run_step 11  "GitHub Desktop (mwt mirror)"           step11_github_desktop
run_step 12  "Discord (.deb)"                        step12_discord
run_step 13  "Zoom (.deb)"                           step13_zoom
run_step 14  "Lutris + Wine (gaming)"                step14_lutris
run_step 15  "Vulkan (Intel) + VA-API"               step15_vulkan_intel
run_step 16  "Atril, screenfetch, vokoscreen"        step16_atril_screenfetch_vokoscreen
run_step 17  "Tilix terminal"                        step17_tilix
run_step 18  "KCalc + Blueman"                       step18_kcalc_blueman
run_step 19  "dmg2img"                               step19_dmg2img
run_step 20  "Choreo v2026.0.3 (.deb)"               step20_choreo
run_step 21  "PathPlanner (AppImage)"                step21_pathplanner
run_step 22  "WPILib 2026.2.1 installer"             step22_wpilib_2026
run_step 23  "Snap + Flatpak setup"                  step23_snap_flatpak_setup
run_step 24  "Extra fonts"                           step24_font_misc
run_step 25  "Cleanup + done"                        step25_cleanup
