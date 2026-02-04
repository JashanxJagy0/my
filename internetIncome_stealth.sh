#!/bin/bash

##################################################################################
# Author: engageub (Modified for Podman + Anti-Detection Stealth)                #
# Description: Podman version of Internet Income.                                #
# STEALTH FEATURES ADDED:                                                        #
# 1. Fake Hardware (Dell/HP) via DMI Spoofing                                    #
# 2. Fake Machine IDs (Unique per container)                                     #
# 3. Randomized MAC Addresses (Vendor specific)                                  #
# 4. Realistic Hostnames (Desktop-User-X)                                        #
##################################################################################

######### DO NOT EDIT THE CODE BELOW UNLESS YOU KNOW WHAT YOU ARE DOING  #########
# Colours
RED="\033[0;31m"
GREEN="\033[0;32m"
YELLOW="\033[0;33m"
NOCOLOUR="\033[0m"

# File names
properties_file="properties.conf"
banner_file="banner.jpg"
proxies_file="proxies.txt"
vpns_file="vpns.txt"
multi_ip_file="multi_ips.txt"
container_names_file="containernames.txt"
subnets_file="subnets.txt"
earnapp_file="earnapp.txt"
earnapp_data_folder="earnappdata"
networks_file="networks.txt"
mysterium_file="mysterium.txt"
mysterium_data_folder="mysterium-data"
uprock_file="uprock.txt"
bitping_data_folder="bitping-data"
urnetwork_data_folder="urnetwork-data"
restart_file="restart.sh"
generate_device_ids_file="generateDeviceIds.sh"
traffmonetizer_data_folder="traffmonetizerdata"
proxyrack_file="proxyrack.txt"
cloudflare_file="cloudflared"
dns_resolver_file="resolv.conf"
ur_proxies_file="ur_proxies.txt"
ur_data_proxies_file="$urnetwork_data_folder/data/.urnetwork/proxy"
required_files=($banner_file $properties_file $restart_file $generate_device_ids_file)
files_to_be_removed=($dns_resolver_file $cloudflare_file $container_names_file $subnets_file $networks_file $mysterium_file $uprock_file)
folders_to_be_removed=($earnapp_data_folder $dns_resolver_file)
back_up_folders=($bitping_data_folder $urnetwork_data_folder $traffmonetizer_data_folder $mysterium_data_folder)
back_up_files=($proxyrack_file $earnapp_file)

# WatchTower container name
WATCH_TOWER_NAME="internetincomewatchtower"

# Mysterium and ebesucher first port
mysterium_first_port=2000
uprock_first_port=6100

#Unique Id
UNIQUE_ID=`cat /dev/urandom | LC_ALL=C tr -dc 'a-f0-9' | dd bs=1 count=32 2>/dev/null`

# Check for Podman
if ! command -v podman &> /dev/null; then
    echo -e "${RED}Podman is not installed. Please install Podman first.${NOCOLOUR}"
    exit 1
fi

# Generate device Ids
generate_device_ids() {
  if [ "$GENERATE_DEVICE_ID" = true ]; then
    echo "Waiting 30 seconds before generating device Ids"
    sleep 30
    bash $generate_device_ids_file
  fi
}

# --- STEALTH HELPER FUNCTIONS ---
generate_mac_address() {
  # Generates a random MAC with a "Dell" vendor prefix (00:14:22) to look legit
  printf '00:14:22:%02x:%02x:%02x' $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256))
}

generate_machine_id() {
  # Generates a 32-character hex string looking like a real Linux machine-id
  cat /dev/urandom | tr -dc 'a-f0-9' | fold -w 32 | head -n 1
}

# Check for open ports (Modified for non-root lsof)
check_open_ports() {
  local first_port=$1
  port_is_open() {
    local port_to_check=$1
    if command -v lsof &>/dev/null; then
      lsof -i :$port_to_check >/dev/null 2>&1
    else
      nc -z localhost $port_to_check  > /dev/null 2>&1
    fi
  }
  while true; do
      if port_is_open "$first_port"; then
        first_port=$((first_port+1))
      else
        break
      fi
  done
  echo $first_port
}

# Execute podman command
execute_podman_command() {
  local container_parameters=("$@")
  local app_name=${container_parameters[0]}
  local container_name=${container_parameters[1]}
  local CONTAINER_ID
  local WATCH_TOWER_LABEL
  
  if [[ "$AUTO_UPDATE_CONTAINERS" == true && "${container_parameters[@]:2}" == *":latest"* && "$container_name" != "$WATCH_TOWER_NAME" ]]; then
    WATCH_TOWER_LABEL='--label=com.centurylinklabs.watchtower.enable=true'
  fi
  
  echo -e "${GREEN}Starting $app_name container (Stealth Mode)..${NOCOLOUR}"
  
  CONTAINER_ID=$(podman run -d $WATCH_TOWER_LABEL --name $container_name $RESTART_POLICY "${container_parameters[@]:2}")

  if [[ -n "$CONTAINER_ID" ]]; then
    echo "$container_name" | tee -a "$container_names_file"
  else
    echo -e "${RED}Failed to start container for $app_name..Exiting..${NOCOLOUR}"
    exit 1
  fi

  # Increase default delay if not set high enough for stealth
  if [[ "$DELAY_BETWEEN_CONTAINER" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    sleep "$DELAY_BETWEEN_CONTAINER"
  fi
}

format_duration() {
  local seconds=$1
  local mins=$((seconds / 60))
  local secs=$((seconds % 60))
  if (( mins > 0 )); then echo "${mins} min ${secs} sec"; else echo "${secs} sec"; fi
}

start_containers() {
  local i=$1
  local proxy=$2
  local vpn_enabled=$3
  local NETWORK_TUN
  local localhost_address="127.0.0.1"
  local local_IP_address
  
  # --- STEALTH HARDWARE GENERATION ---
  # Creates a fake DMI directory for each container index to maintain consistency
  local DMI_DIR="$PWD/.fake_dmi/$i"
  mkdir -p "$DMI_DIR"
  
  # Only generate if they don't exist (persistence)
  if [ ! -f "$DMI_DIR/sys_vendor" ]; then
      echo "Dell Inc." > "$DMI_DIR/sys_vendor"
      echo "Inspiron 15 3000" > "$DMI_DIR/product_name"
      echo "1.0" > "$DMI_DIR/product_version"
      echo "cn-012345-67890-000-$RANDOM" > "$DMI_DIR/product_serial"
      echo $(generate_machine_id) > "$DMI_DIR/machine-id"
  fi
  
  # Create the Stealth Mounts string
  local STEALTH_MOUNTS="-v $DMI_DIR/sys_vendor:/sys/class/dmi/id/sys_vendor:ro,Z \
                        -v $DMI_DIR/product_name:/sys/class/dmi/id/product_name:ro,Z \
                        -v $DMI_DIR/product_version:/sys/class/dmi/id/product_version:ro,Z \
                        -v $DMI_DIR/product_serial:/sys/class/dmi/id/product_serial:ro,Z \
                        -v $DMI_DIR/machine-id:/etc/machine-id:ro,Z"
                        
  # Realistic Hostname (e.g., Desktop-User-101)
  local REALISTIC_HOSTNAME="Desktop-User-$((100+i))"
  
  # Combine into one variable for apps to use
  local COMMON_STEALTH="$STEALTH_MOUNTS --hostname=$REALISTIC_HOSTNAME"

  # Basic DNS setup
  local DNS_VOLUME="-v $PWD/$dns_resolver_file:/etc/resolv.conf:ro,Z" 
  if [[ "$USE_DOCKER_EMBEDDED_DNS" = true ]]; then DNS_VOLUME=""; fi
  if [ ! -f $dns_resolver_file ]; then
    printf 'nameserver 8.8.8.8\nnameserver 8.8.4.4\n' > $dns_resolver_file;
  fi

  LOGS_PARAM="--log-driver k8s-file" 
  if [[ $MAX_MEMORY ]]; then MAX_MEMORY_PARAM="-m $MAX_MEMORY"; fi
  if [[ $MEMORY_RESERVATION ]]; then MEMORY_RESERVATION_PARAM="--memory-reservation=$MEMORY_RESERVATION"; fi
  if [[ $CPU ]]; then CPU_PARAM="--cpus=$CPU"; fi

  # --- PROXY / VPN LOGIC ---
  if [[ $i && $proxy ]]; then
    NETWORK_TUN="--network=container:tun$UNIQUE_ID$i"

    if [ "$MYSTERIUM" = true ]; then
      mysterium_first_port=$(check_open_ports $mysterium_first_port)
      mysterium_port="-p $mysterium_first_port:4449 "
    fi
    if [ "$UPROCK" = true ]; then
      uprock_first_port=$(check_open_ports $uprock_first_port)
      uprock_port="-p $uprock_first_port:5111 "
    fi
    combined_ports=$mysterium_port$uprock_port

    if [ "$vpn_enabled" = true ]; then
       # Gluetun needs NET_ADMIN.
       NETWORK_TUN="--network=container:gluetun$UNIQUE_ID$i"
       podman_parameters=($LOGS_PARAM $proxy --device /dev/net/tun --cap-add=NET_ADMIN $combined_ports --no-healthcheck qmcgaw/gluetun:v3.37.0)
       execute_podman_command "VPN" "gluetun$UNIQUE_ID$i" "${podman_parameters[@]}"

    elif [ "$vpn_enabled" = false ]; then
       # START TUN2SOCKS (Network Provider)
       # Generate a fake Dell MAC address for the network interface
       local CONTAINER_MAC=$(generate_mac_address)
       
       podman pull xjasonlyu/tun2socks:v2.6.0 > /dev/null 2>&1
       TUN_DNS_VOLUME="$DNS_VOLUME"
       
       # Pass MAC Address to spoof the network card
       echo -e "${GREEN}Starting Proxy Tunnel $i (MAC: $CONTAINER_MAC)...${NOCOLOUR}"
       podman_parameters=($LOGS_PARAM $TUN_DNS_VOLUME $MAX_MEMORY_PARAM $CPU_PARAM --mac-address=$CONTAINER_MAC --device /dev/net/tun --cap-add=NET_ADMIN $combined_ports -e PROXY=$proxy xjasonlyu/tun2socks:v2.6.0)
       execute_podman_command "Proxy" "tun$UNIQUE_ID$i" "${podman_parameters[@]}"
    fi
  fi

  # --- APP CONTAINERS (WITH STEALTH INJECTED) ---

  # Mysterium
  if [ "$MYSTERIUM" = true ]; then
    mkdir -p $PWD/$mysterium_data_folder/node$i
    chmod -R 777 $PWD/$mysterium_data_folder/node$i
    # Added $COMMON_STEALTH and :Z
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME --cap-add=NET_ADMIN $NETWORK_TUN -v $PWD/$mysterium_data_folder/node$i:/var/lib/mysterium-node:Z $myst_port mysteriumnetwork/myst:latest service --agreed-terms-and-conditions)
    execute_podman_command "Mysterium" "myst$UNIQUE_ID$i" "${podman_parameters[@]}"
    echo "http://$localhost_address:$mysterium_first_port" |tee -a $mysterium_file
    mysterium_first_port=`expr $mysterium_first_port + 1`
  fi

  # Uprock
  if [ "$UPROCK" = true ]; then
    podman_parameters=($COMMON_STEALTH --platform=linux/amd64 $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN $uprock_container_port -e VNC_PORT=5722 -e WEBSOCKIFY_PORT=5111 -e VNC_PASSWORD="internetincome" ghcr.io/bhavishyadahiya/uprock-docker/uprock:latest)
    execute_podman_command "Uprock" "uprock$UNIQUE_ID$i" "${podman_parameters[@]}"
    echo "http://$localhost_address:$uprock_first_port" |tee -a $uprock_file
    uprock_first_port=`expr $uprock_first_port + 1`
  fi

  # BitPing
  if [[ $BITPING_EMAIL && $BITPING_PASSWORD ]]; then
    mkdir -p $PWD/$bitping_data_folder/data$i/.bitpingd
    chmod -R 777 $PWD/$bitping_data_folder/data$i/.bitpingd
    if [ ! -f "$PWD/$bitping_data_folder/data$i/.bitpingd/node.db" ]; then
        podman run --rm $NETWORK_TUN -v "$PWD/$bitping_data_folder/data$i/.bitpingd:/root/.bitpingd:Z" --entrypoint /app/bitpingd bitping/bitpingd:latest login --email $BITPING_EMAIL --password $BITPING_PASSWORD
    fi
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN -v "$PWD/$bitping_data_folder/data$i/.bitpingd:/root/.bitpingd:Z" bitping/bitpingd:latest)
    execute_podman_command "BitPing" "bitping$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # Repocket
  if [[ $REPOCKET_EMAIL && $REPOCKET_API ]]; then
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN -e RP_EMAIL=$REPOCKET_EMAIL -e RP_API_KEY=$REPOCKET_API repocket/repocket:latest)
    execute_podman_command "Repocket" "repocket$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi
  
  # AntGain
  if [[ $ANTGAIN_API_KEY ]]; then
    if CONTAINER_ID=$(podman run -d --platform=linux/amd64 --name antgain$UNIQUE_ID$i $COMMON_STEALTH $NETWORK_TUN $LOGS_PARAM $DNS_VOLUME --restart always -e ANTGAIN_API_KEY=$ANTGAIN_API_KEY pinors/antgain-cli:latest run); then
      echo "$CONTAINER_ID" | tee -a $containers_file
      echo "antgain$UNIQUE_ID$i" | tee -a $container_names_file
    fi
  fi

  # PacketSDK
  if [[ $PACKET_SDK_APP_KEY ]]; then
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN packetsdk/packetsdk:latest -appkey=$PACKET_SDK_APP_KEY)
    execute_podman_command "PacketSDK" "packetsdk$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # CastarSDK
  if [[ $CASTAR_SDK_KEY ]]; then
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN -e KEY=$CASTAR_SDK_KEY ghcr.io/bhavishyadahiya/castarsdk-docker/castarsdk:latest)
    execute_podman_command "CastarSDK" "castarsdk$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # Traffmonetizer
  if [[ $TRAFFMONETIZER_TOKEN ]]; then
    mkdir -p $PWD/$traffmonetizer_data_folder/data$i
    chmod -R 777 $PWD/$traffmonetizer_data_folder/data$i
    traffmonetizer_volume="-v $PWD/$traffmonetizer_data_folder/data$i:/app/traffmonetizer:Z"
    traffmonetizer_image="--platform=linux/amd64 traffmonetizer/cli_v2:latest"
    # Added $COMMON_STEALTH
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN $traffmonetizer_volume $traffmonetizer_image start accept --device-name $REALISTIC_HOSTNAME --token $TRAFFMONETIZER_TOKEN)
    execute_podman_command "Traffmonetizer" "traffmon$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # Earn Fm
  if [[ $EARN_FM_API ]]; then
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN -e EARNFM_TOKEN=$EARN_FM_API earnfm/earnfm-client:latest)
    execute_podman_command "EarnFm" "earnfm$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # ProxyRack
  if [[ $PROXYRACK_API ]]; then
    # Fake UUID logic
    proxyrack_uuid="random" 
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME --platform=linux/amd64 $NETWORK_TUN -e UUID=$proxyrack_uuid -e DEVICE_NAME=$REALISTIC_HOSTNAME -e API_KEY=$PROXYRACK_API proxyrack/pop:latest)
    execute_podman_command "ProxyRack" "proxyrack$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # IPRoyals
  if [[ $IPROYALS_EMAIL && $IPROYALS_PASSWORD ]]; then
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN iproyal/pawns-cli:latest -email=$IPROYALS_EMAIL -password=$IPROYALS_PASSWORD -device-name=$REALISTIC_HOSTNAME -device-id=$REALISTIC_HOSTNAME -accept-tos)
    execute_podman_command "IPRoyals" "pawns$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # Honeygain
  if [[ $HONEYGAIN_EMAIL && $HONEYGAIN_PASSWORD ]]; then
    honeygain_image="honeygain/honeygain:latest"
    podman_parameters=($COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $NETWORK_TUN $honeygain_image -tou-accept -email $HONEYGAIN_EMAIL -pass $HONEYGAIN_PASSWORD -device $REALISTIC_HOSTNAME)
    execute_podman_command "Honeygain" "honey$UNIQUE_ID$i" "${podman_parameters[@]}"
  fi

  # Earnapp
  if [ "$EARNAPP" = true ]; then
    mkdir -p $PWD/$earnapp_data_folder/data$i
    chmod -R 777 $PWD/$earnapp_data_folder/data$i
    # Added $COMMON_STEALTH
    if CONTAINER_ID=$(podman run -d --health-interval=24h --name earnapp$UNIQUE_ID$i $COMMON_STEALTH $LOGS_PARAM $DNS_VOLUME $RESTART_POLICY $NETWORK_TUN -v $PWD/$earnapp_data_folder/data$i:/etc/earnapp:Z -e EARNAPP_UUID=sdk-node-$RANDOM fazalfarhan01/earnapp:lite); then
      echo "$CONTAINER_ID" | tee -a $containers_file
      echo "earnapp$UNIQUE_ID$i" | tee -a $container_names_file
    fi
  fi
}

# --- Main Execution ---

if [[ "$1" == "--install" ]]; then
  echo -e "${GREEN}Installing Podman...${NOCOLOUR}"
  . /etc/os-release
  if [[ "$ID" == "ubuntu" || "$ID" == "debian" ]]; then
     sudo apt-get update && sudo apt-get install -y podman
  elif [[ "$ID" == "fedora" || "$ID" == "centos" ]]; then
     sudo dnf install -y podman
  else
     echo "Unsupported OS for auto-install. Please install Podman manually."
     exit 1
  fi
  echo "Podman installed."
  exit 0
fi

if [[ "$1" == "--start" ]]; then
  echo -e "\n\nStarting (Stealth Mode with Podman).."
  
  # Read properties
  sed -i 's/\r//g' $properties_file
  while IFS= read -r line; do
    if [[ $line != '#'* && -n $line ]]; then
        key="${line%%=*}"; value="${line#*=}"
        value=$(eval "echo $value"); export "$key"="$value"
    fi
  done < $properties_file

  if [[ ! $DEVICE_NAME ]]; then DEVICE_NAME=ubuntu; fi

  if [ "$USE_DIRECT_CONNECTION" = true ]; then
     echo -e "${YELLOW}Warning: Direct connection leaks your VPS IP. Stealth requires Proxies.${NOCOLOUR}"
     start_containers
  elif [ "$USE_PROXIES" = true ]; then
    if [ ! -f "$proxies_file" ]; then echo "Proxies file missing"; exit 1; fi
    sed -i 's/\r//g' $proxies_file
    i=0
    while IFS= read -r line || [ -n "$line" ]; do
      if [[ "$line" =~ ^[^#].* ]]; then
        i=`expr $i + 1`
        start_containers "$i" "$line"
      fi
    done < $proxies_file
  else
    echo "Please configure Proxies in properties.conf"
  fi

  # Auto Update (Watchtower using Rootless Socket)
  if [ "$AUTO_UPDATE_CONTAINERS" = true ]; then
     USER_SOCKET="/run/user/$(id -u)/podman/podman.sock"
     podman_parameters=($LOGS_PARAM $DNS_VOLUME -e WATCHTOWER_CLEANUP=true -v $USER_SOCKET:/var/run/docker.sock:Z nickfedor/watchtower:latest-dev --label-enable --interval 86400)
     execute_podman_command "WatchTower" "$WATCH_TOWER_NAME" "${podman_parameters[@]}"
  fi
  
  echo -e "${GREEN}All containers processed via Podman (Stealth Active).${NOCOLOUR}"
  exit 0
fi

if [[ "$1" == "--delete" ]]; then
  echo -e "Deleting Containers..."
  if [ -f "$container_names_file" ]; then
    for i in `cat $container_names_file`; do
      podman rm -f $i 2>/dev/null
    done
    rm $container_names_file
  fi
  echo "Done."
  exit 0
fi

if [[ "$1" == "--stop" ]]; then
  if [ -f "$container_names_file" ]; then
    for i in `cat $container_names_file`; do
      podman stop $i 2>/dev/null
    done
  fi
  exit 0
fi

echo -e "Usage: bash internetIncome_stealth.sh [--start | --stop | --delete | --install]"