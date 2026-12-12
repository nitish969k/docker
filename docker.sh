#!/bin/bash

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

# Portable SHA-256 (Linux: sha256sum, macOS: shasum)
file_hash() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

# Run a command as root, using sudo only when needed
as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    else
        sudo "$@"
    fi
}

# Function to update script
update_script() {
    echo -e "${YELLOW}Checking for script updates...${NC}"
    SCRIPT_PATH=$(realpath "$0")
    if ! TEMP_SCRIPT=$(mktemp); then
        echo -e "${RED}Failed to create a temporary file.${NC}"
        return 1
    fi

    if ! curl -fsSL "https://raw.githubusercontent.com/nitish969k/docker/main/docker.sh" -o "$TEMP_SCRIPT"; then
        echo -e "${RED}Failed to download update. Check your internet connection.${NC}"
        rm -f "$TEMP_SCRIPT"
        return 1
    fi

    # Refuse to install anything that is empty or not a valid bash script
    if [ ! -s "$TEMP_SCRIPT" ] || ! head -n 1 "$TEMP_SCRIPT" | grep -q '^#!.*bash' || ! bash -n "$TEMP_SCRIPT" 2>/dev/null; then
        echo -e "${RED}Downloaded file is not a valid script. Update aborted.${NC}"
        rm -f "$TEMP_SCRIPT"
        return 1
    fi

    REMOTE_HASH=$(file_hash "$TEMP_SCRIPT")
    LOCAL_HASH=$(file_hash "$SCRIPT_PATH")

    if [ "$LOCAL_HASH" == "$REMOTE_HASH" ]; then
        echo -e "${GREEN}Script is already up to date.${NC}"
        rm -f "$TEMP_SCRIPT"
    else
        echo -e "${YELLOW}Updating script...${NC}"
        if cp "$TEMP_SCRIPT" "$SCRIPT_PATH" 2>/dev/null; then
            chmod +x "$SCRIPT_PATH"
        elif sudo cp "$TEMP_SCRIPT" "$SCRIPT_PATH"; then
            sudo chmod +x "$SCRIPT_PATH"
        else
            echo -e "${RED}Failed to write update. Try running the script with sudo.${NC}"
            rm -f "$TEMP_SCRIPT"
            return 1
        fi
        rm -f "$TEMP_SCRIPT"
        echo -e "${GREEN}Script updated successfully. Restarting...${NC}"
        exec "$SCRIPT_PATH"
    fi
}

# Function to show menu
echo_menu() {
    clear
    echo -e "${BOLD}${CYAN}========== Docker Manager ==========${NC}"
    echo -e "${CYAN}--- Info ---${NC}"
    echo -e "${GREEN}  1) List all running containers${NC}"
    echo -e "${GREEN}  2) List all stopped containers${NC}"
    echo -e "${GREEN}  3) List all Docker volumes${NC}"
    echo -e "${GREEN}  4) Show overall disk usage${NC}"
    echo -e "${GREEN}  5) Show disk usage by container name${NC}"
    echo -e "${GREEN}  6) Show full storage stats (images/volumes/cache)${NC}"
    echo -e "${GREEN} 18) Show log file size by container${NC}"
    echo -e "${CYAN}--- Control ---${NC}"
    echo -e "${YELLOW}  7) Start all containers${NC}"
    echo -e "${YELLOW}  8) Stop all running containers${NC}"
    echo -e "${YELLOW}  9) Restart all running containers${NC}"
    echo -e "${CYAN}--- Cleanup ---${NC}"
    echo -e "${RED} 10) Remove all stopped containers${NC}"
    echo -e "${RED} 11) Remove all unused volumes${NC}"
    echo -e "${RED} 12) Remove all unused images${NC}"
    echo -e "${RED} 13) Prune entire Docker system${NC}"
    echo -e "${RED} 14) Clear Docker build cache${NC}"
    echo -e "${CYAN}--- Other ---${NC}"
    echo -e "${YELLOW} 15) Configure SELinux & restart Nginx${NC}"
    echo -e "${YELLOW} 16) Update this script${NC}"
    echo -e "${YELLOW} 17) Install as 'dhelp' command${NC}"
    echo -e "${BLUE}  0) Exit${NC}"
    echo -e "${BOLD}${CYAN}====================================${NC}"
    echo -ne "${CYAN}Enter your choice: ${NC}"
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
        18)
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
        7)
            STOPPED=$(docker ps -aq --filter "status=exited" --filter "status=created")
            if [ -n "$STOPPED" ]; then
                echo -e "${YELLOW}Starting all stopped containers...${NC}"
                docker start $STOPPED
            else
                echo -e "${CYAN}No stopped containers to start.${NC}"
            fi
            pause
            ;;
        8)
            if [ -n "$(docker ps -q)" ]; then
                echo -e "${YELLOW}Stopping all running containers...${NC}"
                docker stop $(docker ps -q)
            else
                echo -e "${CYAN}No running containers to stop.${NC}"
            fi
            pause
            ;;
        9)
            if [ -n "$(docker ps -q)" ]; then
                echo -e "${YELLOW}Restarting all running containers...${NC}"
                docker restart $(docker ps -q)
            else
                echo -e "${CYAN}No running containers to restart.${NC}"
            fi
            pause
            ;;
        10)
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
        11)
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
        12)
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
        13)
            echo -e "${RED}This will remove all stopped containers, unused networks, unused images, and build cache.${NC}"
            echo -e "${CYAN}Volumes are kept. Use option 11 to remove unused volumes.${NC}"
            if confirm; then
                docker system prune -af
                echo -e "${GREEN}Docker system pruned.${NC}"
            else
                echo -e "${CYAN}Cancelled.${NC}"
            fi
            pause
            ;;
        14)
            echo -e "${RED}This will clear all Docker build cache.${NC}"
            if confirm; then
                docker builder prune -af
                echo -e "${GREEN}Build cache cleared.${NC}"
            else
                echo -e "${CYAN}Cancelled.${NC}"
            fi
            pause
            ;;
        15)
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
        16)
            update_script
            pause
            ;;
        17)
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
