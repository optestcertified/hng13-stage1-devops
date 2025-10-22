# Dockerized Application Deployment Script

A robust, production-grade Bash script for automating the setup, deployment, and configuration of Dockerized applications on remote Linux servers.

## Features

- 🔐 Secure SSH-based deployment
- 🐳 Docker and Docker Compose support
- 🔄 Reverse proxy configuration with Nginx
- 📝 Comprehensive logging and error handling
- 🧹 Idempotent operations and cleanup capabilities
- ✅ Extensive validation and health checks

## Prerequisites

### Local Machine
- Bash 4.0+
- Git
- SSH client
- curl

### Remote Server
- Ubuntu 18.04+ or CentOS 7+ (tested on Ubuntu 20.04/22.04)
- SSH access with key-based authentication
- sudo privileges for the deployment user

## Installation

1. **Make the script executable:**
   ```bash
   chmod +x deploy.sh

    Clone or download the script to your local machine

Usage
Basic Deployment
bash

./deploy.sh

The script will prompt for:

    Git Repository URL

    Personal Access Token (PAT)

    Branch name (default: main)

    Remote server username

    Remote server IP address

    SSH key path

    Application port

Cleanup Deployment
bash

./deploy.sh --cleanup

Other Options
bash

./deploy.sh --help      # Show help message
./deploy.sh --version   # Show version information

Configuration
Git Repository Requirements

    Must contain either Dockerfile or docker-compose.yml

    Accessible via Personal Access Token

    Default branch should be main (configurable)

SSH Key Setup

    Generate SSH key pair if not exists:
    bash

ssh-keygen -t rsa -b 4096 -C "deploy@example.com"

Copy public key to remote server:
bash

ssh-copy-id -i ~/.ssh/id_rsa user@remote-server

Personal Access Token

Create a PAT with repository read access from your Git provider:

    GitHub: Settings → Developer settings → Personal access tokens

    GitLab: Preferences → Access Tokens

    Azure DevOps: User settings → Personal access tokens

What the Script Does
1. Local Setup

    Validates all input parameters

    Clones/pulls the Git repository

    Verifies Docker configuration files

2. Remote Environment Setup

    Updates system packages

    Installs Docker, Docker Compose, and Nginx

    Configures Docker group permissions

    Enables and starts required services

3. Application Deployment

    Transfers project files to remote server

    Builds Docker images

    Runs containers in detached mode

    Performs health checks and logs inspection

4. Nginx Configuration

    Sets up reverse proxy on port 80

    Configures health check endpoint

    Validates and reloads Nginx configuration

5. Validation

    Checks Docker container status

    Tests internal application access

    Verifies Nginx reverse proxy functionality

    Performs external accessibility tests

Logging

The script creates timestamped log files in the format:
text

deploy_YYYYMMDD_HHMMSS.log

Logs include:

    All operations with timestamps

    Success/failure status

    Error messages and stack traces

    Remote command outputs

Error Handling

    Comprehensive input validation

    SSH connection testing

    Graceful failure with meaningful error codes

    Automatic cleanup on interruption

    Detailed error messages and suggestions

Exit Codes

    0: Success

    1: Input validation error

    2: SSH connection failure

    3: Remote command execution error

    4: File transfer error

    5: Git operations error

    6: Docker configuration error

Security Considerations

    SSH Key Security: Protect your private SSH key with proper permissions

    PAT Security: Use minimal-scope PATs and rotate regularly

    Firewall: Ensure required ports (22, 80, 443) are open on remote server

    User Permissions: Use dedicated deployment users with limited privileges

Troubleshooting
Common Issues

    SSH Connection Failed

        Verify SSH key path and permissions

        Check remote server accessibility

        Ensure SSH service is running on remote server

    Docker Permission Denied

        User needs to be in docker group: sudo usermod -aG docker $USER

        Log out and log back in after group changes

    Application Not Accessible

        Check container logs: docker logs <container_name>

        Verify application port configuration

        Check Nginx status: sudo systemctl status nginx

    Git Clone/Pull Failures

        Verify PAT has correct permissions

        Check repository URL and branch name

        Ensure network connectivity to Git provider

Debug Mode

For detailed debugging, run with:
bash

bash -x ./deploy.sh

Example Deployment
bash

$ ./deploy.sh
=== Dockerized Application Deployment ===

Git Repository URL: https://github.com/username/my-docker-app.git
Personal Access Token: ************
Branch name [main]: develop
Remote server username: deployer
Remote server IP address: 192.168.1.100
SSH key path: /home/user/.ssh/id_rsa
Application port: 8080

[INFO] Starting deployment process...
[SUCCESS] Deployment completed successfully!

Application deployed successfully!
Access your application at: http://192.168.1.100
Detailed logs available in: deploy_20231201_143052.log

Contributing

    Fork the repository

    Create a feature branch

    Make your changes

    Test thoroughly

    Submit a pull request
