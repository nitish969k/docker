#!/bin/bash

# Script version: keep in sync with the VERSION file in the repo
SCRIPT_VERSION="2.0"
REPO_RAW_URL="https://raw.githubusercontent.com/nitish969k/docker/main"

# Define colors
RED='\033[31m'
GREEN='\033[32m'
YELLOW='\033[33m'
BLUE='\033[34m'
CYAN='\033[36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# Prompt user to confirm destructive actions
confirm() {
    echo -ne "${RED}${BOLD}Are you sure? This cannot be undone. [y/N]: ${NC}"
    read -r answer
    [[ "$answer" =~ ^[Yy]$ ]]
}

# Pause before returning to menu
pause() {
    echo -ne "\n${CYAN}Press Enter to continue...${NC}"
    read -r _
}

# Run a command as root, using sudo only when needed
as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    else
        sudo "$@"
    fi
}

# Let the user pick a container from a numbered list.
# Usage: pick_container [all]   ("all" includes stopped containers)
# On success sets PICKED to the container name and returns 0; returns 1 if cancelled or none.
pick_container() {
    local ps_args=() names=() line i=0 sel
    PICKED=""
    [ "$1" = "all" ] && ps_args=(-a)

    while IFS= read -r line; do
        names+=("${line%%$'\t'*}")
        i=$((i + 1))
        printf "  ${GREEN}%3d)${NC} %s\n" "$i" "${line//$'\t'/  |  }"
    done < <(docker ps "${ps_args[@]}" --format '{{.Names}}\t{{.Status}}\t{{.Image}}')

    if [ "$i" -eq 0 ]; then
        if [ "$1" = "all" ]; then
            echo -e "${CYAN}No containers found.${NC}"
        else
            echo -e "${CYAN}No running containers.${NC}"
        fi
        return 1
    fi

    echo -ne "\n${CYAN}Select a container [1-${i}, Enter to cancel]: ${NC}"
    read -r sel
    if [[ "$sel" =~ ^[0-9]+$ ]] && [ "$sel" -ge 1 ] && [ "$sel" -le "$i" ]; then
        PICKED="${names[$((sel - 1))]}"
        return 0
    fi
    [ -n "$sel" ] && echo -e "${RED}Invalid selection.${NC}"
    echo -e "${CYAN}Cancelled.${NC}"
    return 1
}

# Returns 0 if version $1 is newer than version $2 (dot-separated numbers, e.g. 2.0 vs 1.10)
version_gt() {
    local IFS=.
    local -a a=($1) b=($2)
    local i x y n=${#a[@]}
    [ "${#b[@]}" -gt "$n" ] && n=${#b[@]}
    for ((i = 0; i < n; i++)); do
        x=${a[$i]:-0}; y=${b[$i]:-0}
        ((10#$x > 10#$y)) && return 0
        ((10#$x < 10#$y)) && return 1
    done
    return 1
}

# Function to update script: compares SCRIPT_VERSION with the VERSION file on GitHub
update_script() {
    echo -e "${YELLOW}Checking for script updates...${NC}"
    local script_path remote_version temp_script downloaded_version
    script_path=$(realpath "$0")

    remote_version=$(curl -fsSL "$REPO_RAW_URL/VERSION" 2>/dev/null | head -n 1 | tr -d '[:space:]')
    if [[ ! "$remote_version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
        echo -e "${RED}Could not read the latest version. Check your internet connection.${NC}"
        return 1
    fi

    echo -e "  Installed version : ${BOLD}${SCRIPT_VERSION}${NC}"
    echo -e "  Latest version    : ${BOLD}${remote_version}${NC}"

    if ! version_gt "$remote_version" "$SCRIPT_VERSION"; then
        echo -e "${GREEN}Script is already up to date.${NC}"
        return 0
    fi

    if ! temp_script=$(mktemp); then
        echo -e "${RED}Failed to create a temporary file.${NC}"
        return 1
    fi

    echo -e "${YELLOW}Downloading version ${remote_version}...${NC}"
    if ! curl -fsSL "$REPO_RAW_URL/docker.sh" -o "$temp_script"; then
        echo -e "${RED}Failed to download update. Check your internet connection.${NC}"
        rm -f "$temp_script"
        return 1
    fi

    # Refuse to install anything that is empty or not a valid bash script
    if [ ! -s "$temp_script" ] || ! head -n 1 "$temp_script" | grep -q '^#!.*bash' || ! bash -n "$temp_script" 2>/dev/null; then
        echo -e "${RED}Downloaded file is not a valid script. Update aborted.${NC}"
        rm -f "$temp_script"
        return 1
    fi

    # The downloaded script must be the version the VERSION file announced
    downloaded_version=$(sed -n 's/^SCRIPT_VERSION="\(.*\)"$/\1/p' "$temp_script" | head -n 1)
    if [ "$downloaded_version" != "$remote_version" ]; then
        echo -e "${RED}Version mismatch: VERSION file says ${remote_version}, script says ${downloaded_version:-unknown}. Update aborted.${NC}"
        rm -f "$temp_script"
        return 1
    fi

    echo -e "${YELLOW}Installing...${NC}"
    if cp "$temp_script" "$script_path" 2>/dev/null; then
        chmod +x "$script_path"
    elif sudo cp "$temp_script" "$script_path"; then
        sudo chmod +x "$script_path"
    else
        echo -e "${RED}Failed to write update. Try running the script with sudo.${NC}"
        rm -f "$temp_script"
        return 1
    fi
    rm -f "$temp_script"
    echo -e "${GREEN}Updated to version ${remote_version}. Restarting...${NC}"
    exec "$script_path"
}

# ---------- Menu layout ----------
# Entries: "h|<color>|<TITLE>" = section header, "<n>|<label>" = option, "" = spacer.
# The left column is shown first, then the right one (or below it on narrow terminals).
MENU_LEFT=(
    "h|$GREEN|INFO"
    "1|Running containers"
    "2|Stopped containers"
    "3|Volumes"
    "4|Disk usage overview"
    "5|Disk usage by container"
    "6|Full storage stats"
    "7|Log file size by container"
    ""
    "h|$YELLOW|CONTROL"
    "8|Start all containers"
    "9|Stop all containers"
    "10|Restart all containers"
)
MENU_RIGHT=(
    "h|$BLUE|CONTAINER"
    "11|Follow container logs"
    "12|Shell into container"
    ""
    "h|$RED|CLEANUP"
    "13|Remove stopped containers"
    "14|Remove unused volumes"
    "15|Remove unused images"
    "16|Prune entire system"
    "17|Clear build cache"
    ""
    "h|$CYAN|OTHER"
    "18|SELinux & restart Nginx"
    "19|Update this script"
    "20|Install 'dhelp' command"
)
COL_W=37   # visible width of one column
COL_GAP=3

# Print N copies of a (possibly multi-byte) character
repeat_char() {
    local out="" n
    for ((n = 0; n < $2; n++)); do out+="$1"; done
    printf '%s' "$out"
}

# Format menu entries into COL_LINES, each exactly COL_W visible characters wide
build_column() {
    local entry color="$NC" num label title
    COL_LINES=()
    for entry in "$@"; do
        if [ -z "$entry" ]; then
            COL_LINES+=("$(printf '%*s' "$COL_W" '')")
        elif [[ "$entry" == h\|* ]]; then
            color="${entry#h|}"; title="${color#*|}"; color="${color%%|*}"
            COL_LINES+=("${BOLD}${color}${title}${NC} ${color}$(repeat_char '─' $((COL_W - ${#title} - 1)))${NC}")
        else
            num="${entry%%|*}"; label="${entry#*|}"
            COL_LINES+=("${color}$(printf '%4s' "$num")${NC}  $(printf '%-*s' $((COL_W - 6)) "$label")")
        fi
    done
}

# Status: Docker version, container counts, disk space (pass "narrow" to split it over two lines)
status_line() {
    local info version running stopped dir usage
    if ! info=$(docker info --format '{{.ServerVersion}} {{.ContainersRunning}} {{.ContainersStopped}}' 2>/dev/null); then
        echo -e " ${RED}${BOLD}● Docker daemon not reachable${NC}"
        return
    fi
    read -r version running stopped <<< "$info"
    dir=/var/lib/docker; [ -d "$dir" ] || dir=/
    usage=$(df -P -h "$dir" 2>/dev/null | awk 'NR==2 {print $5, $4}')
    local pct="${usage%% *}" free="${usage#* }" dcolor="$GREEN"
    pct="${pct%\%}"
    if [[ "$pct" =~ ^[0-9]+$ ]]; then
        [ "$pct" -ge 75 ] && dcolor="$YELLOW"
        [ "$pct" -ge 90 ] && dcolor="$RED"
    fi
    local sep="   "
    [ "$1" = "narrow" ] && sep="\n "
    echo -e " Docker ${BOLD}${version}${NC}   ${GREEN}● ${running} running${NC}   ${YELLOW}○ ${stopped} stopped${NC}${sep}Disk ${dcolor}${pct}% used${NC} (${free} free)"
}

# Function to show menu
echo_menu() {
    local cols width left right i n rows host title_pad
    cols=$(tput cols 2>/dev/null || echo 80)
    if [ "$cols" -ge $((COL_W * 2 + COL_GAP + 2)) ]; then
        width=$((COL_W * 2 + COL_GAP))
    else
        width=$COL_W
    fi

    clear
    host=$(hostname -s 2>/dev/null || hostname)
    title_pad=$((width - 14 - 2 - ${#SCRIPT_VERSION} - ${#host} - 6))
    [ "$title_pad" -lt 1 ] && title_pad=1
    echo -e " ${CYAN}$(repeat_char '━' "$width")${NC}"
    echo -e " ${BOLD}${CYAN}DOCKER MANAGER${NC} ${CYAN}v${SCRIPT_VERSION}${NC}$(printf '%*s' "$title_pad" '')host: ${BOLD}${host}${NC}"
    echo -e " ${CYAN}$(repeat_char '━' "$width")${NC}"
    if [ "$width" -gt "$COL_W" ]; then status_line; else status_line narrow; fi
    echo ""

    build_column "${MENU_LEFT[@]}";  left=("${COL_LINES[@]}")
    build_column "${MENU_RIGHT[@]}"; right=("${COL_LINES[@]}")

    if [ "$width" -gt "$COL_W" ]; then
        rows=${#left[@]}; [ "${#right[@]}" -gt "$rows" ] && rows=${#right[@]}
        for ((i = 0; i < rows; i++)); do
            echo -e " ${left[$i]:-$(printf '%*s' "$COL_W" '')}$(printf '%*s' "$COL_GAP" '')${right[$i]}"
        done
    else
        for i in "${left[@]}" "" "${right[@]}"; do echo -e " $i"; done
    fi

    echo ""
    echo -e " ${CYAN}$(repeat_char '─' "$width")${NC}"
    echo -e " ${BLUE}   0${NC}  Exit"
    echo ""
    n=$(printf '%s\n' "${MENU_LEFT[@]}" "${MENU_RIGHT[@]}" | grep -oE '^[0-9]+' | sort -n | tail -1)
    echo -ne " ${BOLD}Choose an option [0-${n}]: ${NC}"
}

if ! command -v docker >/dev/null 2>&1; then
    echo -e "${RED}Docker is not installed or not in PATH.${NC}"
    exit 1
fi
if ! docker info >/dev/null 2>&1; then
    echo -e "${YELLOW}Warning: cannot reach the Docker daemon (is it running, and do you have permission?).${NC}"
    echo -e "${YELLOW}Most options will fail until this is fixed.${NC}"
    pause
fi

while true; do
    echo_menu
    read -r choice
    echo ""
    case "$choice" in
        1)
            echo -e "${GREEN}Running containers:${NC}"
            docker ps
            pause
            ;;
        2)
            echo -e "${GREEN}Stopped containers:${NC}"
            docker ps -a --filter "status=exited"
            pause
            ;;
        3)
            echo -e "${GREEN}Docker volumes:${NC}"
            docker volume ls
            pause
            ;;
        4)
            echo -e "${GREEN}Docker disk usage:${NC}"
            docker system df
            pause
            ;;
        5)
            echo -e "${GREEN}Disk usage by container:${NC}"
            docker ps --format "table {{.Names}}\t{{.Size}}"
            pause
            ;;
        6)
            echo -e "${BOLD}${CYAN}========== Storage Stats ==========${NC}\n"

            echo -e "${BOLD}${CYAN}-- Images --${NC}"
            ALL_IMAGE_IDS=$(docker images -q --no-trunc | sort -u)
            USED_IMAGE_IDS=$(docker ps -aq | xargs docker inspect --format '{{.Image}}' 2>/dev/null | sort -u)
            TOTAL_IMAGES=$(printf '%s\n' "$ALL_IMAGE_IDS" | grep -c .)
            DANGLING_IMAGES=$(docker images -q --no-trunc -f "dangling=true" | sort -u | grep -c .)
            USED_IMAGES=$(comm -12 <(printf '%s\n' "$ALL_IMAGE_IDS") <(printf '%s\n' "$USED_IMAGE_IDS") | grep -c .)
            UNUSED_IMAGES=$((TOTAL_IMAGES - USED_IMAGES))
            echo -e "  Total images  : ${GREEN}${TOTAL_IMAGES}${NC}"
            echo -e "  Used          : ${GREEN}${USED_IMAGES}${NC}"
            echo -e "  Unused        : ${YELLOW}${UNUSED_IMAGES}${NC}"
            echo -e "  Dangling      : ${RED}${DANGLING_IMAGES}${NC}"
            echo ""

            echo -e "${BOLD}${CYAN}-- Volumes --${NC}"
            TOTAL_VOLS=$(docker volume ls -q | wc -l | tr -d ' ')
            UNUSED_VOLS=$(docker volume ls -q --filter dangling=true | wc -l | tr -d ' ')
            USED_VOLS=$((TOTAL_VOLS - UNUSED_VOLS))
            echo -e "  Total volumes : ${GREEN}${TOTAL_VOLS}${NC}"
            echo -e "  Used          : ${GREEN}${USED_VOLS}${NC}"
            echo -e "  Unused        : ${RED}${UNUSED_VOLS}${NC}"
            echo ""

            echo -e "${BOLD}${CYAN}-- Containers --${NC}"
            RUNNING=$(docker ps -q | wc -l | tr -d ' ')
            STOPPED_C=$(docker ps -aq --filter "status=exited" | wc -l | tr -d ' ')
            echo -e "  Running       : ${GREEN}${RUNNING}${NC}"
            echo -e "  Stopped       : ${YELLOW}${STOPPED_C}${NC}"
            echo ""

            echo -e "${BOLD}${CYAN}-- Disk Usage Summary --${NC}"
            docker system df
            echo ""

            echo -e "${BOLD}${CYAN}-- Build Cache --${NC}"
            docker builder du 2>/dev/null || echo -e "  ${YELLOW}Build cache info not available.${NC}"

            echo -e "\n${BOLD}${CYAN}====================================${NC}"
            pause
            ;;
        7)
            CONTAINER_IDS=$(docker ps -aq)
            if [ -z "$CONTAINER_IDS" ]; then
                echo -e "${CYAN}No containers found.${NC}"
                pause
                continue
            fi
            echo -e "${GREEN}Log file size by container (smallest to largest):${NC}"
            # Log files live under /var/lib/docker, which is usually root-only
            if ! as_root true; then
                echo -e "${RED}Root access is needed to read container log files.${NC}"
                pause
                continue
            fi
            LOG_SIZES=$(
                for id in $CONTAINER_IDS; do
                    name=$(docker inspect --format '{{.Name}}' "$id" | sed 's/^\///')
                    path=$(docker inspect --format '{{.LogPath}}' "$id")
                    if [ -n "$path" ] && as_root test -f "$path"; then
                        size=$(as_root du -sh "$path" | awk '{print $1}')
                        printf '%s\t%s\n' "$size" "$name"
                    fi
                done | sort -h
            )
            if [ -n "$LOG_SIZES" ]; then
                printf 'SIZE\tCONTAINER\n%s\n' "$LOG_SIZES"
            else
                echo -e "${CYAN}No log files found (containers may use a non-file log driver, or Docker runs in a VM).${NC}"
            fi
            pause
            ;;
        8)
            STOPPED=$(docker ps -aq --filter "status=exited" --filter "status=created")
            if [ -n "$STOPPED" ]; then
                echo -e "${YELLOW}Starting all stopped containers...${NC}"
                docker start $STOPPED
            else
                echo -e "${CYAN}No stopped containers to start.${NC}"
            fi
            pause
            ;;
        9)
            if [ -n "$(docker ps -q)" ]; then
                echo -e "${YELLOW}Stopping all running containers...${NC}"
                docker stop $(docker ps -q)
            else
                echo -e "${CYAN}No running containers to stop.${NC}"
            fi
            pause
            ;;
        10)
            if [ -n "$(docker ps -q)" ]; then
                echo -e "${YELLOW}Restarting all running containers...${NC}"
                docker restart $(docker ps -q)
            else
                echo -e "${CYAN}No running containers to restart.${NC}"
            fi
            pause
            ;;
        11)
            echo -e "${GREEN}Follow logs for which container?${NC}"
            if pick_container all; then
                echo -e "${CYAN}Showing last 100 lines of '${PICKED}' and following. Press Ctrl+C to return to the menu.${NC}\n"
                # Ctrl+C stops 'docker logs' but not this script
                trap ':' INT
                docker logs -f --tail 100 "$PICKED"
                trap - INT
                echo ""
            fi
            pause
            ;;
        12)
            echo -e "${GREEN}Open a shell in which container?${NC}"
            if pick_container; then
                echo -e "${CYAN}Opening a shell in '${PICKED}'. Type 'exit' to return to the menu.${NC}\n"
                # Use bash if the container has it, otherwise sh
                if ! docker exec -it "$PICKED" sh -c 'command -v bash >/dev/null 2>&1 && exec bash || exec sh'; then
                    echo -e "\n${RED}Could not open a shell (the container may have no shell, e.g. a distroless image).${NC}"
                fi
            fi
            pause
            ;;
        13)
            STOPPED=$(docker ps -aq --filter "status=exited")
            if [ -n "$STOPPED" ]; then
                echo -e "${RED}This will remove all stopped containers.${NC}"
                if confirm; then
                    docker container prune -f
                    echo -e "${GREEN}Stopped containers removed.${NC}"
                else
                    echo -e "${CYAN}Cancelled.${NC}"
                fi
            else
                echo -e "${CYAN}No stopped containers to remove.${NC}"
            fi
            pause
            ;;
        14)
            if [ -n "$(docker volume ls -q --filter dangling=true)" ]; then
                echo -e "${RED}This will remove all unused volumes.${NC}"
                if confirm; then
                    docker volume prune -f
                    echo -e "${GREEN}Unused volumes removed.${NC}"
                else
                    echo -e "${CYAN}Cancelled.${NC}"
                fi
            else
                echo -e "${CYAN}No unused volumes to remove.${NC}"
            fi
            pause
            ;;
        15)
            if [ -n "$(docker images -q)" ]; then
                echo -e "${RED}This will remove all unused images.${NC}"
                if confirm; then
                    docker image prune -af
                    echo -e "${GREEN}Unused images removed.${NC}"
                else
                    echo -e "${CYAN}Cancelled.${NC}"
                fi
            else
                echo -e "${CYAN}No images to remove.${NC}"
            fi
            pause
            ;;
        16)
            echo -e "${RED}This will remove all stopped containers, unused networks, unused images, and build cache.${NC}"
            echo -e "${CYAN}Volumes are kept. Use option 14 to remove unused volumes.${NC}"
            if confirm; then
                docker system prune -af
                echo -e "${GREEN}Docker system pruned.${NC}"
            else
                echo -e "${CYAN}Cancelled.${NC}"
            fi
            pause
            ;;
        17)
            echo -e "${RED}This will clear all Docker build cache.${NC}"
            if confirm; then
                docker builder prune -af
                echo -e "${GREEN}Build cache cleared.${NC}"
            else
                echo -e "${CYAN}Cancelled.${NC}"
            fi
            pause
            ;;
        18)
            if ! command -v sestatus >/dev/null 2>&1 || ! command -v setenforce >/dev/null 2>&1; then
                echo -e "${RED}SELinux tools not found on this system.${NC}"
                pause
                continue
            fi
            echo -e "${YELLOW}Current SELinux status:${NC}"
            sestatus
            echo -e "${RED}This sets SELinux to permissive mode (policy is no longer enforced) and restarts Nginx.${NC}"
            echo -e "${CYAN}The change lasts until the next reboot.${NC}"
            if ! confirm; then
                echo -e "${CYAN}Cancelled.${NC}"
                pause
                continue
            fi
            echo -e "${YELLOW}Setting SELinux to permissive mode...${NC}"
            if ! as_root setenforce 0; then
                echo -e "${RED}Failed to change SELinux mode.${NC}"
                pause
                continue
            fi
            echo -e "${YELLOW}Updated SELinux status:${NC}"
            sestatus
            echo -e "${YELLOW}Restarting Nginx...${NC}"
            if as_root systemctl restart nginx; then
                echo -e "${GREEN}Done.${NC}"
            else
                echo -e "${RED}Failed to restart Nginx.${NC}"
            fi
            pause
            ;;
        19)
            update_script
            pause
            ;;
        20)
            SCRIPT_PATH=$(realpath "$0")
            SYMLINK="/usr/bin/dhelp"
            if [ -L "$SYMLINK" ] || [ -e "$SYMLINK" ]; then
                if [ -L "$SYMLINK" ]; then
                    echo -e "${CYAN}Symlink already exists: ${SYMLINK} -> $(readlink "$SYMLINK")${NC}"
                else
                    echo -e "${RED}${SYMLINK} already exists and is not a symlink (it may belong to another program).${NC}"
                fi
                echo -ne "${YELLOW}Overwrite it? [y/N]: ${NC}"
                read -r answer
                if [[ ! "$answer" =~ ^[Yy]$ ]]; then
                    echo -e "${CYAN}Cancelled.${NC}"
                    pause
                    continue
                fi
            fi
            if ln -sf "$SCRIPT_PATH" "$SYMLINK" 2>/dev/null; then
                echo -e "${GREEN}Symlink created: you can now run 'dhelp' from anywhere.${NC}"
            else
                echo -e "${YELLOW}Permission denied. Retrying with sudo...${NC}"
                if sudo ln -sf "$SCRIPT_PATH" "$SYMLINK"; then
                    echo -e "${GREEN}Symlink created: you can now run 'dhelp' from anywhere.${NC}"
                else
                    echo -e "${RED}Failed to create symlink. Try running the script with sudo.${NC}"
                fi
            fi
            pause
            ;;
        0)
            echo -e "${BLUE}Exiting.${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}Invalid option. Please try again.${NC}"
            pause
            ;;
    esac
done
