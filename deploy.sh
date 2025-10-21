deploy.sh

#!/bin/bash

set -e # makes the script exit on any error
set -o pipefail # makes the script exit if any command in a pipeline fails

# saves output from the script to a log file with a unique timestamp
LOGFILE="deploy_$(date +'%Y%m%d_%H%M%S').log"
exec > >(tee -i "$LOGFILE") 2>&1

echo "Starting deployment script..."

# Step 1: Collect Parameters from User Inputs

read -p "Enter your Git Repository URL: " GIT_REPO
read -p "Enter your Personal Access Token (PAT): " GIT_PAT
read -p "Enter the branch name (default: main): " BRANCH
BRANCH=${BRANCH:-main} # default to 'main' if no input

read -p "Enter remote server username: " REMOTE_USER
read -p "Enter remote server IP address: " REMOTE_IP
read -p "Enter SSH key path (e.g., ~/.ssh/id_rsa): " SSH_KEY_PATH
read -p "Enter application internal port (e.g., 3000): " APP_PORT

echo "validating parameters..."

# Validate the user inputs
if [[ -z "$GIT_REPO" || -z "$GIT_PAT" || -z "$REMOTE_USER" || -z "$REMOTE_IP" || -z "$SSH_KEY_PATH" || -z "$APP_PORT" ]]; then
    echo "Error: All parameters are required."
    exit 1
fi

# Validate the SSH key file

if [[ ! -f "$SSH_KEY_PATH" ]]; then
  echo "The SSH key file was not found at $SSH_KEY_PATH"
  exit 1
fi

echo "Parameters validated successfully."

# Step 2: Clone the Repository
echo "Cloning the repository..."

#Get the GIT repo name from the URL.
REPO_NAME=$(basename "$GIT_REPO" .git)

# Clone or pull the repository
# Check if the repo directory already exists
# If it does, pull the latest changes; if not, clone the repo
if [ -d "$REPO_NAME" ]; then
    echo "The Repo '$REPO_NAME' already exists. Pulling latest changes..."
    cd "$REPO_NAME" || exit 1
    git pull origin "$BRANCH" || { echo "Failed to pull updates."; exit 1; }
else
    echo "Cloning new repo from GitHub..."
    AUTH_REPO_URL=$(echo "$GIT_REPO" | sed "s#https://#https://$GIT_PAT@#") # Inject PAT into the URL
    git clone -b "$BRANCH" "$AUTH_REPO_URL" || { echo "Repo clone failed."; exit 1; } # Clone the specified branch
    cd "$REPO_NAME" || exit 1
fi

echo ""
echo "Checking for Docker configuration files..."

# Verify Dockerfile or docker-compose file exists
if [ -f "Dockerfile" ]; then
    echo "Dockerfile found. Ready for Docker build."
elif [ -f "docker-compose.yml" ] || [ -f "docker-compose.yaml" ]; then
    echo "docker-compose file found. Ready for Docker Compose deployment."
else
    echo "No Dockerfile or docker-compose.yml file found in this repository."
    exit 1
fi

echo "Docker setup verification complete."
#Check SSH Connectivity to Remote Server
echo ""
echo "Testing connection to remote server..."

# Test SSH connectivity to the remote server
echo ""
echo "🔍 Checking SSH connectivity to $REMOTE_IP..."
ssh -i "$SSH_KEY_PATH" -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" "echo 'SSH connection OK'" >/dev/null 2>&1

if [ $? -eq 0 ]; then
    echo "✅ SSH connection successful: $REMOTE_USER@$REMOTE_IP"
else
    echo "❌ Unable to reach server via SSH. Check your firewall, username, or SSH key path."
    exit 1
fi

#5: Setup the Remote Server Environment
echo "Setting up the remote server environment..."
echo "This might take some time. Please wait..."

# Run everything on the remote server
ssh -T -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" <<EOF
set -e  # Stop if any command fails
echo ""
echo "Updating system packages..."
sudo apt update -y && sudo apt upgrade -y

# Check and install Docker if missing
if ! command -v docker >/dev/null 2>&1; then
    echo "Docker not found. Installing Docker..."
    sudo apt install -y apt-transport-https ca-certificates curl software-properties-common
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo apt-key add -
    sudo add-apt-repository "deb [arch=amd64] https://download.docker.com/linux/ubuntu focal stable"
    sudo apt update -y
    sudo apt install -y docker-ce docker-ce-cli containerd.io
    echo "Docker installed successfully."
else
    echo "Docker is already installed."
fi

# Check and install Docker Compose if missing
if ! command -v docker-compose >/dev/null 2>&1; then
    echo "Installing Docker Compose..."
    sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
    sudo chmod +x /usr/local/bin/docker-compose
    echo "Docker Compose installed successfully."
else
    echo "Docker Compose is already installed."
fi

# Check and install Nginx if missing
if ! command -v nginx >/dev/null 2>&1; then
    echo "Installing Nginx..."
    sudo apt install -y nginx
    echo "Nginx installed successfully."
else
    echo "Nginx is already installed."
fi

# Add current user to the Docker group (avoids sudo)
if ! groups $REMOTE_USER | grep -q docker; then
    echo "Adding user $REMOTE_USER to the Docker group..."
    sudo usermod -aG docker $REMOTE_USER
fi


# Enable and start services
echo ""
echo "Enabling and starting required services..."
sudo systemctl enable docker
sudo systemctl start docker
sudo systemctl enable nginx
sudo systemctl start nginx

# Show installed versions
echo ""
echo "Installed versions:"
docker --version
docker-compose --version || echo "docker-compose not found"
nginx -v || echo "nginx not found"

echo ""
echo "✅ Remote environment setup complete."
EOF

#6: Deploy the Dockerized Application
echo ""
echo "Transferring project files to the remote server..."

# Create app directory
ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" "mkdir -p ~/app"

# Transfer project files with rsync (idempotent)
rsync -avz -e "ssh -i $SSH_KEY_PATH -o StrictHostKeyChecking=no" --exclude '.git' "./" "$REMOTE_USER@$REMOTE_IP:~/app/" || {
    echo "Failed to transfer project files."
    exit 1
}

echo "Files transferred successfully."

# Build and run Docker containers remotely
echo "Building and running Docker containers on remote server..."

ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" "APP_PORT=$APP_PORT bash -s" <<'EOF'
cd ~/app || exit 1

# Stop old containers if any
if [ -f "docker-compose.yml" ] || [ -f "docker-compose.yaml" ]; then
    echo "Using docker-compose to deploy..."
    docker-compose down || true
    docker-compose up -d --build
else
    echo "Using Dockerfile to deploy..."
    docker stop app_container 2>/dev/null || true
    docker rm app_container 2>/dev/null || true
    docker build -t myapp:latest .
    docker run -d -p $APP_PORT:$APP_PORT --name app_container myapp:latest
fi

# Check running containers
echo ""
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

# Quick health check
if docker ps | grep -q "app_container"; then
    echo "App container is running."
else
    echo "App container failed to start. Check logs."
    docker logs app_container || true
    exit 1
fi

# Check if app is listening on the port
if ss -tuln | grep -q ":$APP_PORT"; then
    echo "Application is listening on port $APP_PORT."
else
    echo "Application is not listening on port $APP_PORT. Check Docker setup."
    exit 1
fi
EOF

echo ""
echo "🎉 Docker deployment complete and verified!"


#7: Configure Nginx as a Reverse Proxy ---
echo ""
echo "Configuring Nginx as a reverse proxy..."

ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" bash <<'EOF'
NGINX_CONF="/etc/nginx/sites-available/myapp"
APP_PORT=3000  # or $APP_PORT if exported

# Create Nginx config for the app
sudo bash -c 'cat > /etc/nginx/sites-available/myapp <<NGINXCONF
server {
    listen 80;
    server_name _;

    location / {
        proxy_pass http://127.0.0.1:'"$APP_PORT"';
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
NGINXCONF'

# Enable site and reload Nginx
sudo ln -sf /etc/nginx/sites-available/myapp /etc/nginx/sites-enabled/myapp

# Disable default Nginx site if it exists
sudo rm -f /etc/nginx/sites-enabled/default

sudo nginx -t && sudo systemctl reload nginx

echo "Nginx configured successfully as a reverse proxy."
EOF

#8: Validate Deployment ---

echo ""
echo "🔍 Validating deployment on remote server..."

ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" bash <<EOF
set -e

echo ""
echo "Checking Docker service status..."
if systemctl is-active --quiet docker; then
    echo "Docker is running."
else
    echo "Docker service is not active."
    exit 1
fi

echo ""
echo "Checking running containers..."
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" || {
    echo "Unable to list running containers."
    exit 1
}

# Check if app container exists and is running
if docker ps | grep -q "app_container"; then
    echo "Application container is up and running."
else
    echo "Application container is not running!"
    exit 1
fi

echo ""
echo "Checking Nginx status..."
if systemctl is-active --quiet nginx; then
    echo "Nginx service is running."
else
    echo "Nginx service is not running."
    exit 1
fi

echo ""
echo "⚙️ Testing local HTTP access..."
if curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1 | grep -q "200"; then
    echo "App is responding correctly via Nginx (HTTP 200)."
else
    echo "App did not respond correctly. Check Nginx or container logs."
    exit 1
fi
EOF

echo ""
echo "🎉 Deployment validation complete! Everything looks good!"


# 9: Logging & Error Handling Setup ---

# Trap errors and exit signals
trap 'echo "An unexpected error occurred. Check $LOGFILE for details."; exit 1' ERR
trap 'echo "Script interrupted by user. Exiting gracefully..."; exit 1' INT

# Function for graceful exit messages
cleanup() {
    echo ""
    echo "Deployment completed at: $(date)"
    echo "Log file saved at: $LOGFILE"
}
trap cleanup EXIT


# --- Optional Cleanup Mode ---

if [ "$1" = "--cleanup" ]; then
  echo "Cleanup mode activated. Removing deployed resources..."
  ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" bash <<EOF
docker stop app_container 2>/dev/null || true
docker rm app_container 2>/dev/null || true
docker system prune -af
sudo rm -rf ~/app
sudo rm -f /etc/nginx/sites-available/myapp /etc/nginx/sites-enabled/myapp
sudo systemctl reload nginx
EOF

  echo "Cleanup complete."
  exit 0
fi

