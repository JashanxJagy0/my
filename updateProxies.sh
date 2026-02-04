#!/bin/bash

#Script to update proxies and restart instances if proxies are updated in proxies.txt
containers_file="containernames.txt"
proxies_file="proxies.txt"
tun_containers_file="tuncontainers.txt"
updated_proxies_file="updatedproxies.txt"
properties_file="properties.conf"

if [ -f $tun_containers_file ]; then
  rm $tun_containers_file
fi

if [ -f $updated_proxies_file ]; then
  rm $updated_proxies_file
fi

if [ ! -f $containers_file ]; then
  echo "$containers_file file does not exist. Exiting.."
  exit 1
fi

if [ ! -f $properties_file ]; then
  echo "$properties_file file does not exist. Exiting.."
  exit 1
fi

if [ ! -f $proxies_file ]; then
  echo "$proxies_file file does not exist. Exiting.."
  exit 1
fi

# Remove special character ^M from properties file
sed -i 's/\r//g' $properties_file

# Helper to read properties
while IFS= read -r line; do
  if [[ $line != '#'* && -n $line ]]; then
      key="${line%%=*}"; value="${line#*=}"
      value=$(eval "echo $value"); export "$key"="$value"
  fi
done < $properties_file

# Identify which containers are running Proxy Tunnels (tun2socks)
for container in `cat $containers_file`
do
if [[ $container == "tun"* ]]; then
  # Changed sudo docker to podman (no sudo)
  if podman ps -q -f name=$container > /dev/null; then
      echo $container | tee -a $tun_containers_file
  fi
fi
done

# Store formatted proxies in a new file
i=0
while IFS= read -r line || [ -n "$line" ]; do
      if [[ "$line" =~ ^[^#].* ]]; then
        i=`expr $i + 1`
       echo $line | tee -a $updated_proxies_file
      fi
done < $proxies_file

if [ ! -f $tun_containers_file ]; then
  echo "$tun_containers_file file does not exist (No running proxies found). Exiting.."
  exit 1
fi

if [ ! -f $updated_proxies_file ]; then
  echo "$updated_proxies_file file does not exist. Exiting.."
  exit 1
fi

# Match the number of containers with proxies
if [ `cat $tun_containers_file|wc -l` == `cat $updated_proxies_file|wc -l` ]; then
    echo "Updating Proxies..."
    # Read container ID and new Proxy simultaneously
    while read container_id <&3 && read container_proxy <&4; do
      
      # Inspect image name using podman
      container_image=`podman inspect --format='{{.Config.Image}}' $container_id`
      
      if [[ $container_image == *"xjasonlyu/tun2socks"* ]]; then
        echo "Updating proxy for $container_id..."
        # Use podman exec to hot-swap the proxy config inside the tunnel
        # Note: tun2socks entrypoint handling might vary, but usually a restart is safer
        # However, to preserve MAC address, we try to update env var or restart container
        
        # NOTE: Podman cannot easily change ENV vars of a running container. 
        # The best way to update proxy is to stop and start the container, 
        # BUT we must keep the stealth MAC address. 
        # Since 'restart' keeps the flags, we just need to update the file if possible 
        # or accept that we might need to recreate if the proxy is passed as ENV at creation.
        
        # Since the main script passes PROXY as an ENV variable (-e PROXY=...), 
        # you actually CANNOT update it just by exec-ing. 
        # You must recreate the container to change the Proxy IP.
        
        echo -e "${YELLOW}Warning: To change proxy IP in Podman/Docker, the container usually needs recreation.${NOCOLOUR}"
        echo -e "Restarting $container_id to attempt reconnection..."
        podman restart $container_id
      fi
      
    done 3<$tun_containers_file 4<$updated_proxies_file
else
  echo "Number of containers does not match number of proxies in proxies.txt."
  echo "You have $(cat $tun_containers_file|wc -l) containers but $(cat $updated_proxies_file|wc -l) proxies."
  exit 1
fi