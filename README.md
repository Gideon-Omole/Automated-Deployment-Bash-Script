**Name:** Gideon Osaze Omole  
**Slack Username:** GideonO  
**Email** gideonomole9@gmail.com

# Automated Docker Deployment Script

This project contains a **Bash script** that automates the process of deploying a Dockerized web application to a remote Linux server (such as an Azure VM, EC2 instance, or any host accessible via SSH).

The script installs required dependencies (**Docker**, **Docker Compose**, and **Nginx**), transfers your source code, builds your Docker image, runs the container, and sets up **Nginx** as a reverse proxy to serve your app over HTTP.

---

##  What the Script Does

Here’s a breakdown of what happens when you run `deploy.sh`:

### 1. Prompts for Basic Info
You’ll be asked for:
- Your GitHub repository URL  
- Personal Access Token (PAT)  
- Branch name  
- Remote server details (username + IP)  
- SSH key path  
- App internal port

### 2. Validates Everything
The script checks that:
- The SSH key file exists  
- All required inputs are filled  
- Nothing destructive happens without confirmation

### 3. Fetches or Updates Your Repo
If the repository already exists locally, it pulls the latest changes.  
If not, it clones a fresh copy using your GitHub **Personal Access Token (PAT)** for authentication.

### 4. Checks for Docker Configuration
Looks for a `Dockerfile` or `docker-compose.yml` in the repo before continuing.

### 5. Verifies SSH Access
Makes sure the remote server is reachable before proceeding with setup.

### 6. Sets Up the Remote Environment
Installs or updates:
- Docker  
- Docker Compose  
- Nginx  
- Basic utilities like `curl` and `git`

### 7. Transfers Your Project Files
Uses `rsync` to sync your local project directory to `~/app` on the remote host.

### 8. Builds and Runs the App Container
- If using Docker Compose → runs `docker-compose up -d --build`
- Otherwise → builds from `Dockerfile` and runs manually

### 9. Configures Nginx as a Reverse Proxy
Nginx listens on port `80` and forwards traffic to your app running on the internal container port (e.g., `3000`).

### 10. Validates the Deployment
Verifies that:
- Docker and Nginx are running  
- The container is active  
- The app responds with HTTP `200` through Nginx locally

### 11. Logs Everything
Every deployment run is logged in a timestamped file like:



---

##  Requirements

### Local Machine (Client)
- Linux or WSL  
- `bash`, `git`, `rsync`, `ssh` installed  
- Network access to the remote server  

### Remote Server (Target)
- Ubuntu 20.04+ (or Debian-based distro)  
- Public IP address  
- SSH access (port 22 open)  
- `sudo` privileges  

### Other Prerequisites
- GitHub Personal Access Token (PAT) with **repo read** permissions  
- Your app must have a valid **Dockerfile** or **docker-compose.yml**  
- Know your app’s internal port (e.g., `3000`)

---

## How to Use

### 1. Clone this deployment project
```bash
git clone https://github.com/<your-username>/Automated-Deployment-Bash-Script.git
cd Automated-Deployment-Bash-Script
```

### 2. Make the script executable
```
chmod +x deploy.sh
```

### 3. Deploy the script
```
./deploy.sh
```

### 4. Provide the required inputs
The script will prompt you for:
Git Repository URL - 
Personal Access Token (PAT) -
Branch - 
Remote Server Username -
Remote Server IP - 
SSH Key Path -
App Port -

Once confirmed, it takes care of:

System setup

Docker build

Container start

Nginx proxy setup

Deployment validation

## Example Deplyment Flow

### Deployment Started

**Git Repository**: [https://github.com/yourname/myapp.git](https://github.com/yourname/myapp.git)  
**Branch**: `main`  
**Remote Server**:  
- **Username**: `azureuser`  
- **IP Address**: `51.142.200.96`  
- **SSH Key Path**: `/home/ubuntu/.ssh/id_rsa`  
**Application Port**: `3000`

---
### Validation & Preparation

- Inputs validated  
- Source code prepared  
  - Repository already exists  
  - Pulled latest changes

---
### SSH & Environment Setup

- SSH connection to `51.142.200.96`: OK  
- Environment setup  
  - Docker installed  
  - Nginx installed

---
### Deployment Steps

- Files copied to remote server  
- App container deployed via Docker  
- Nginx reverse proxy configured

---

### Deployment Validation
- Docker: Running  
- Nginx: Running  
- Application: Responding OK

---

## Deployment Complete

**Log saved**: `deploy_20251021_103020.log`




