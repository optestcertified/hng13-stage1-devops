#!/bin/bash

set -euo pipefail

# Script metadata
SCRIPT_NAME="deploy.sh"
VERSION="1.0.0"
LOG_FILE="deploy_$(date +%Y%m%d_%H%M%S).log"

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Global variables
GIT_REPO=""
GIT_PAT=""
BRANCH="main"
REMOTE_USER=""
REMOTE_IP=""
SSH_KEY_PATH=""
APP_PORT=""
PROJECT_DIR=""
REPO_NAME=""
CLEANUP=false
DOCKERFILE_TEMPLATE="Dockerfile.template"

# Trap signals for cleanup
trap 'error_handler "Script interrupted" $?' INT TERM

# Logging functions
log() {
    local level=$1
    local message=$2
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${BLUE}[${timestamp}]${NC} ${level}: ${message}" | tee -a "$LOG_FILE"
}

log_info() {
    log "INFO" "$1"
}

log_warn() {
    log "${YELLOW}WARN${NC}" "$1"
}

log_error() {
    log "${RED}ERROR${NC}" "$1"
}

log_success() {
    log "${GREEN}SUCCESS${NC}" "$1"
}

# Error handling
error_handler() {
    local error_msg=$1
    local exit_code=${2:-1}
    log_error "$error_msg (Exit code: $exit_code)"
    exit $exit_code
}

# Validation functions
validate_input() {
    if [[ -z "$GIT_REPO" ]]; then
        error_handler "Git repository URL is required" 1
    fi
    
    if [[ -z "$GIT_PAT" ]]; then
        error_handler "Personal Access Token is required" 1
    fi
    
    if [[ -z "$REMOTE_USER" ]]; then
        error_handler "Remote server username is required" 1
    fi
    
    if [[ -z "$REMOTE_IP" ]]; then
        error_handler "Remote server IP address is required" 1
    fi
    
    if [[ -z "$SSH_KEY_PATH" ]]; then
        error_handler "SSH key path is required" 1
    fi
    
    if [[ ! -f "$SSH_KEY_PATH" ]]; then
        error_handler "SSH key file not found: $SSH_KEY_PATH" 1
    fi
    
    if [[ -z "$APP_PORT" ]]; then
        error_handler "Application port is required" 1
    fi
    
    if ! [[ "$APP_PORT" =~ ^[0-9]+$ ]] || [ "$APP_PORT" -lt 1 ] || [ "$APP_PORT" -gt 65535 ]; then
        error_handler "Application port must be a valid port number (1-65535)" 1
    fi
}

validate_ssh_connection() {
    log_info "Testing SSH connection to $REMOTE_USER@$REMOTE_IP"
    
    if ! ssh -i "$SSH_KEY_PATH" -o ConnectTimeout=10 -o BatchMode=yes -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" "echo 'SSH connection successful'" &>/dev/null; then
        error_handler "SSH connection failed to $REMOTE_USER@$REMOTE_IP" 2
    fi
    
    log_success "SSH connection validated"
}

# SSH command execution with error handling
run_remote() {
    local command="$1"
    local description="${2:-Executing remote command}"
    
    log_info "$description"
    
    if ! ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "$REMOTE_USER@$REMOTE_IP" "$command"; then
        error_handler "Remote command failed: $description" 3
    fi
}

# SCP file transfer with error handling
transfer_files() {
    local source="$1"
    local destination="$2"
    local description="${3:-Transferring files}"
    
    log_info "$description"
    
    if ! scp -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no -r "$source" "$REMOTE_USER@$REMOTE_IP:$destination"; then
        error_handler "File transfer failed: $description" 4
    fi
}

# User input collection
collect_parameters() {
    echo -e "${BLUE}=== Dockerized Application Deployment ===${NC}"
    echo
    
    read -p "Git Repository URL: " GIT_REPO
    read -s -p "Personal Access Token: " GIT_PAT
    echo
    read -p "Branch name [main]: " BRANCH
    BRANCH=${BRANCH:-main}
    read -p "Remote server username: " REMOTE_USER
    read -p "Remote server IP address: " REMOTE_IP
    read -p "SSH key path: " SSH_KEY_PATH
    read -p "Application port: " APP_PORT
    
    # Extract repository name from URL
    REPO_NAME=$(basename -s .git "$GIT_REPO")
    PROJECT_DIR="/home/$REMOTE_USER/$REPO_NAME"
}

# Dockerfile generation
generate_dockerfile() {
    log_info "Generating Dockerfile for the application"
    
    cat > Dockerfile << 'EOF'
# Multi-stage build for production
FROM node:18-alpine as builder

WORKDIR /app

# Copy package files
COPY package*.json ./
RUN npm ci --only=production

# Copy source code
COPY . .

# Runtime stage
FROM node:18-alpine as runtime

RUN apk add --no-cache curl

WORKDIR /app

# Copy built application from builder stage
COPY --from=builder /app .

# Create non-root user
RUN addgroup -g 1001 -S nodejs && \
    adduser -S nodejs -u 1001 && \
    chown -R nodejs:nodejs /app

USER nodejs

# Health check
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD curl -f http://localhost:${PORT:-3000}/health || exit 1

# Expose port
EXPOSE ${PORT:-3000}

# Start application
CMD ["node", "server.js"]
EOF

    log_success "Generated default Dockerfile"

    # Also create a simple package.json if not present
    if [[ ! -f "package.json" ]]; then
        cat > package.json << 'EOF'
{
  "name": "dockerized-app",
  "version": "1.0.0",
  "description": "Dockerized application",
  "main": "server.js",
  "scripts": {
    "start": "node server.js",
    "dev": "nodemon server.js"
  },
  "dependencies": {
    "express": "^4.18.0"
  },
  "engines": {
    "node": ">=18.0.0"
  }
}
EOF
        log_success "Generated default package.json"
    fi

    # Create a simple server.js if not present
    if [[ ! -f "server.js" ]]; then
        cat > server.js << 'EOF'
const express = require('express');
const app = express();
const PORT = process.env.PORT || 3000;

// Middleware
app.use(express.json());

// Health check endpoint
app.get('/health', (req, res) => {
    res.status(200).json({ 
        status: 'OK', 
        timestamp: new Date().toISOString(),
        uptime: process.uptime()
    });
});

// Main endpoint
app.get('/', (req, res) => {
    res.json({
        message: 'Dockerized Application is running!',
        environment: process.env.NODE_ENV || 'development',
        port: PORT,
        timestamp: new Date().toISOString()
    });
});

// Start server
app.listen(PORT, '0.0.0.0', () => {
    console.log(`Server running on port ${PORT}`);
    console.log(`Health check available at http://0.0.0.0:${PORT}/health`);
});

module.exports = app;
EOF
        log_success "Generated default server.js"
    fi
}

# Docker Compose file generation
generate_docker_compose() {
    log_info "Generating docker-compose.yml for the application"
    
    cat > docker-compose.yml << EOF
version: '3.8'

services:
  app:
    build:
      context: .
      dockerfile: Dockerfile
    ports:
      - "${APP_PORT}:${APP_PORT}"
    environment:
      - PORT=${APP_PORT}
      - NODE_ENV=production
    restart: unless-stopped
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:${APP_PORT}/health"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 40s
    networks:
      - app-network

networks:
  app-network:
    driver: bridge

volumes:
  app-data:
EOF

    log_success "Generated docker-compose.yml"
}

# Repository management
setup_repository() {
    log_info "Setting up repository"
    
    if [[ -d "$REPO_NAME" ]]; then
        log_warn "Repository already exists, pulling latest changes"
        cd "$REPO_NAME"
        
        # Configure Git credentials
        git config --local user.name "deployer"
        git config --local user.email "deployer@localhost"
        
        # Pull latest changes
        if ! git pull origin "$BRANCH"; then
            error_handler "Failed to pull latest changes from $BRANCH" 5
        fi
    else
        # Clone repository with PAT authentication
        local repo_url=$(echo "$GIT_REPO" | sed "s#https://#https://$GIT_PAT@#")
        
        if ! git clone -b "$BRANCH" "$repo_url"; then
            error_handler "Failed to clone repository" 5
        fi
        
        cd "$REPO_NAME"
    fi
    
    log_success "Repository setup completed"
    
    # Check for Docker configuration files
    local has_dockerfile=false
    local has_docker_compose=false
    
    if [[ -f "Dockerfile" ]]; then
        has_dockerfile=true
        log_success "Dockerfile found"
    fi
    
    if [[ -f "docker-compose.yml" ]]; then
        has_docker_compose=true
        log_success "docker-compose.yml found"
    fi
    
    # Generate missing Docker files
    if [[ "$has_dockerfile" == false ]] && [[ "$has_docker_compose" == false ]]; then
        log_warn "No Docker configuration found. Generating default Docker setup..."
        generate_dockerfile
        generate_docker_compose
    elif [[ "$has_dockerfile" == false ]]; then
        log_warn "Dockerfile not found. Generating default Dockerfile..."
        generate_dockerfile
    elif [[ "$has_docker_compose" == false ]]; then
        log_warn "docker-compose.yml not found. Generating default docker-compose.yml..."
        generate_docker_compose
    fi
    
    # Validate generated Dockerfile
    if [[ ! -f "Dockerfile" ]]; then
        error_handler "Dockerfile generation failed" 6
    fi
    
    log_success "Docker configuration verified"
}

# Remote environment setup
setup_remote_environment() {
    log_info "Setting up remote environment"
    
    # Update system packages
    run_remote "
        sudo apt-get update && \
        sudo apt-get upgrade -y
    " "Updating system packages"
    
    # Install Docker
    run_remote "
        if ! command -v docker &> /dev/null; then
            sudo apt-get install -y apt-transport-https ca-certificates curl gnupg lsb-release && \
            curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg && \
            echo \"deb [arch=amd64 signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu \$(lsb_release -cs) stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null && \
            sudo apt-get update && \
            sudo apt-get install -y docker-ce docker-ce-cli containerd.io
        fi
    " "Installing Docker"
    
    # Install Docker Compose
    run_remote "
        if ! command -v docker-compose &> /dev/null; then
            sudo curl -L \"https://github.com/docker/compose/releases/latest/download/docker-compose-\$(uname -s)-\$(uname -m)\" -o /usr/local/bin/docker-compose && \
            sudo chmod +x /usr/local/bin/docker-compose
        fi
    " "Installing Docker Compose"
    
    # Install Nginx
    run_remote "
        if ! command -v nginx &> /dev/null; then
            sudo apt-get install -y nginx
        fi
    " "Installing Nginx"
    
    # Install curl for health checks
    run_remote "
        if ! command -v curl &> /dev/null; then
            sudo apt-get install -y curl
        fi
    " "Installing curl"
    
    # Add user to docker group
    run_remote "
        if ! groups $REMOTE_USER | grep -q docker; then
            sudo usermod -aG docker $REMOTE_USER
        fi
    " "Adding user to Docker group"
    
    # Enable and start services
    run_remote "
        sudo systemctl enable docker nginx && \
        sudo systemctl start docker nginx
    " "Enabling and starting services"
    
    # Verify installations
    run_remote "
        echo 'Docker version:' && docker --version && \
        echo 'Docker Compose version:' && docker-compose --version && \
        echo 'Nginx version:' && nginx -v
    " "Verifying installations"
    
    log_success "Remote environment setup completed"
}

# Application deployment
deploy_application() {
    log_info "Deploying application"
    
    # Create project directory on remote
    run_remote "mkdir -p $PROJECT_DIR" "Creating project directory"
    
    # Transfer project files
    transfer_files "." "$PROJECT_DIR" "Transferring project files"
    
    # Build and run application
    run_remote "
        cd $PROJECT_DIR && \
        sudo chown -R $REMOTE_USER:$REMOTE_USER . && \
        chmod +x *.sh 2>/dev/null || true
    " "Setting up project permissions"
    
    # Stop existing containers
    run_remote "
        cd $PROJECT_DIR && \
        if [ -f 'docker-compose.yml' ]; then
            docker-compose down || true
        fi && \
        docker stop ${REPO_NAME}_app 2>/dev/null || true && \
        docker rm ${REPO_NAME}_app 2>/dev/null || true
    " "Stopping existing containers"
    
    # Build and start application
    if run_remote "cd $PROJECT_DIR && test -f docker-compose.yml"; then
        run_remote "
            cd $PROJECT_DIR && \
            docker-compose up -d --build
        " "Starting application with Docker Compose"
    else
        run_remote "
            cd $PROJECT_DIR && \
            docker build -t ${REPO_NAME}:latest . && \
            docker run -d --name ${REPO_NAME}_app -p $APP_PORT:$APP_PORT -e PORT=$APP_PORT ${REPO_NAME}:latest
        " "Starting application with Docker"
    fi
    
    # Wait for application to start
    log_info "Waiting for application to start..."
    sleep 30
    
    # Check container status
    run_remote "
        echo '=== Container Status ===' && \
        docker ps --filter 'name=${REPO_NAME}' --format 'table {{.Names}}\\t{{.Status}}' && \
        echo '' && \
        echo '=== Recent Logs ===' && \
        docker logs ${REPO_NAME}_app 2>&1 | tail -20
    " "Checking container status and logs"
    
    # Test application health
    if run_remote "curl -f http://localhost:$APP_PORT > /dev/null 2>&1 || curl -f http://127.0.0.1:$APP_PORT > /dev/null 2>&1"; then
        log_success "Application is responding on port $APP_PORT"
    else
        log_warn "Application may not be fully healthy - check logs above"
    fi
    
    log_success "Application deployment completed"
}

# Nginx configuration
configure_nginx() {
    log_info "Configuring Nginx as reverse proxy"
    
    local nginx_config="/etc/nginx/sites-available/${REPO_NAME}"
    local nginx_enabled="/etc/nginx/sites-enabled/${REPO_NAME}"
    
    # Create Nginx configuration
    run_remote "
        sudo tee $nginx_config > /dev/null <<EOF
server {
    listen 80;
    server_name $REMOTE_IP;
    
    location / {
        proxy_pass http://127.0.0.1:$APP_PORT;
        proxy_set_header Host \\$host;
        proxy_set_header X-Real-IP \\$remote_addr;
        proxy_set_header X-Forwarded-For \\$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \\$scheme;
    }
    
    # Health check endpoint
    location /health {
        proxy_pass http://127.0.0.1:$APP_PORT/health;
        access_log off;
    }
}
EOF
    " "Creating Nginx configuration"
    
    # Enable site
    run_remote "
        sudo ln -sf $nginx_config $nginx_enabled && \
        sudo rm -f /etc/nginx/sites-enabled/default && \
        sudo nginx -t && \
        sudo systemctl reload nginx
    " "Enabling Nginx site and reloading"
    
    log_success "Nginx configuration completed"
}

# Deployment validation
validate_deployment() {
    log_info "Validating deployment"
    
    # Check Docker service
    run_remote "
        sudo systemctl is-active docker && \
        sudo systemctl is-active nginx
    " "Checking service status"
    
    # Check container health
    local container_count=$(run_remote "docker ps --filter 'name=${REPO_NAME}' --filter 'status=running' --quiet | wc -l")
    
    if [[ "$container_count" -gt 0 ]]; then
        log_success "Found $container_count running container(s)"
    else
        error_handler "No containers running" 7
    fi
    
    # Test local access
    if run_remote "curl -s -o /dev/null -w '%{http_code}' http://localhost:$APP_PORT | grep -q '200\|301\|302'"; then
        log_success "Application is accessible internally on port $APP_PORT"
    else
        log_warn "Application may not be fully accessible internally"
    fi
    
    # Test through Nginx
    if run_remote "curl -s -o /dev/null -w '%{http_code}' http://localhost/health | grep -q '200\|301\|302'"; then
        log_success "Nginx reverse proxy is working correctly"
    else
        log_warn "Nginx proxy may have issues - check configuration"
    fi
    
    # External test (from local machine)
    log_info "Testing external access..."
    if curl -s -o /dev/null -w '%{http_code}' "http://$REMOTE_IP" | grep -q '200\|301\|302'; then
        log_success "External access test successful"
    else
        log_warn "External access test failed - application may not be accessible from outside"
    fi
    
    # Final status check
    run_remote "
        echo '=== Final Deployment Status ===' && \
        echo 'Containers:' && \
        docker ps --filter 'name=${REPO_NAME}' --format 'table {{.Names}}\\t{{.Status}}\\t{{.Ports}}' && \
        echo '' && \
        echo 'Nginx sites:' && \
        ls /etc/nginx/sites-enabled/ && \
        echo '' && \
        echo 'Application URL: http://$REMOTE_IP'
    " "Final deployment status"
    
    log_success "Deployment validation completed"
}

# Cleanup function
cleanup_environment() {
    log_info "Starting cleanup process"
    
    run_remote "
        cd $PROJECT_DIR && \
        if [ -f 'docker-compose.yml' ]; then
            docker-compose down
        fi && \
        docker stop ${REPO_NAME}_app 2>/dev/null || true && \
        docker rm ${REPO_NAME}_app 2>/dev/null || true && \
        docker rmi ${REPO_NAME}:latest 2>/dev/null || true && \
        sudo rm -f /etc/nginx/sites-available/${REPO_NAME} && \
        sudo rm -f /etc/nginx/sites-enabled/${REPO_NAME} && \
        sudo systemctl reload nginx && \
        rm -rf $PROJECT_DIR
    " "Removing application and configuration"
    
    log_success "Cleanup completed"
}

# Main deployment function
main_deployment() {
    log_info "Starting deployment process"
    
    validate_input
    validate_ssh_connection
    setup_repository
    setup_remote_environment
    deploy_application
    configure_nginx
    validate_deployment
    
    log_success "Deployment completed successfully!"
    echo
    echo -e "${GREEN}Application deployed successfully!${NC}"
    echo -e "${GREEN}Access your application at: http://$REMOTE_IP${NC}"
    echo -e "${GREEN}Detailed logs available in: $LOG_FILE${NC}"
}

# Usage information
show_usage() {
    echo "Usage: $0 [OPTIONS]"
    echo
    echo "Options:"
    echo "  -c, --cleanup    Clean up deployed resources"
    echo "  -h, --help       Show this help message"
    echo "  -v, --version    Show version information"
    echo
    echo "Description:"
    echo "  Automated deployment of Dockerized applications to remote Linux servers"
    echo "  Includes automatic Dockerfile generation if not present in repository"
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -c|--cleanup)
            CLEANUP=true
            shift
            ;;
        -h|--help)
            show_usage
            exit 0
            ;;
        -v|--version)
            echo "$SCRIPT_NAME version $VERSION"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            show_usage
            exit 1
            ;;
    esac
done

# Main execution
main() {
    if [[ "$CLEANUP" == true ]]; then
        collect_parameters
        validate_input
        validate_ssh_connection
        cleanup_environment
    else
        collect_parameters
        main_deployment
    fi
}

# Run main function
main "$@"
