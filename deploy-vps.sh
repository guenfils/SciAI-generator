#!/bin/bash

# Script de despliegue automático para SciAI Generator en VPS Contabo
# Uso: ./deploy-vps.sh IP_VPS DOMINIO

set -e

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Función para imprimir mensajes
print_message() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_step() {
    echo -e "${BLUE}[STEP]${NC} $1"
}

# Verificar argumentos
if [ $# -ne 2 ]; then
    print_error "Uso: $0 <IP_VPS> <DOMINIO>"
    echo "Ejemplo: $0 192.168.1.100 tudominio.com"
    exit 1
fi

SERVER_IP="$1"
DOMAIN="$2"
APP_NAME="sciai-generator"

print_message "Iniciando despliegue de SciAI Generator en $SERVER_IP"

# Verificar si estamos en el directorio correcto
if [ ! -f "package.json" ]; then
    print_error "Por favor ejecuta este script desde el directorio raíz del proyecto"
    exit 1
fi

# Verificar dependencias locales
print_step "Verificando dependencias locales..."
command -v docker >/dev/null 2>&1 || { print_error "Docker no está instalado"; exit 1; }
command -v ssh >/dev/null 2>&1 || { print_error "SSH no está instalado"; exit 1; }
command -v scp >/dev/null 2>&1 || { print_error "SCP no está instalado"; exit 1; }

# Paso 1: Construir la aplicación localmente
print_step "Construyendo la aplicación localmente..."
npm ci
npm run build

# Paso 2: Preparar archivos de configuración
print_step "Preparando archivos de configuración..."

# Crear archivo .env de producción
cat > .env.production << EOF
# Database
DATABASE_URL=file:./dev.db

# Next.js
NEXTAUTH_SECRET=$(openssl rand -base64 32)
NEXTAUTH_URL=https://$DOMAIN

# Application Settings
NODE_ENV=production
MAX_TOKENS=500

# Placeholder para API keys - deben ser configuradas manualmente
OPENAI_API_KEY=your-openai-api-key-here
ANTHROPIC_API_KEY=your-anthropic-api-key-here
GOOGLE_AI_API_KEY=your-google-ai-key-here
DEEPSEEK_API_KEY=your-deepseek-api-key-here
XAI_API_KEY=your-xai-api-key-here
ZHIPU_API_KEY=your-zhipu-api-key-here
MISTRAL_API_KEY=your-mistral-api-key-here

# Payment Gateway Keys (placeholder)
STRIPE_SECRET_KEY=your-stripe-secret-key-here
STRIPE_PUBLISHABLE_KEY=your-stripe-publishable-key-here
PAYPAL_CLIENT_ID=your-paypal-client-id-here
PAYPAL_CLIENT_SECRET=your-paypal-client-secret-here
EOF

# Crear configuración de Nginx
cat > nginx-production.conf << EOF
events {
    worker_connections 1024;
}

http {
    upstream app {
        server localhost:3000;
    }

    # HTTP redirect to HTTPS
    server {
        listen 80;
        server_name $DOMAIN www.$DOMAIN;
        return 301 https://\$server_name\$request_uri;
    }

    # HTTPS server
    server {
        listen 443 ssl http2;
        server_name $DOMAIN www.$DOMAIN;

        # SSL configuration (Let's Encrypt)
        ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
        ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;

        # SSL security settings
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers HIGH:!aNULL:!MD5;
        ssl_prefer_server_ciphers on;

        # Security headers
        add_header X-Frame-Options DENY;
        add_header X-Content-Type-Options nosniff;
        add_header X-XSS-Protection "1; mode=block";
        add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

        # Gzip compression
        gzip on;
        gzip_vary on;
        gzip_min_length 1024;
        gzip_proxied any;
        gzip_comp_level 6;
        gzip_types
            text/plain
            text/css
            text/xml
            text/javascript
            application/json
            application/javascript
            application/xml+rss
            application/atom+xml
            image/svg+xml;

        # Main application
        location / {
            proxy_pass http://app;
            proxy_http_version 1.1;
            proxy_set_header Upgrade \$http_upgrade;
            proxy_set_header Connection 'upgrade';
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;
            proxy_cache_bypass \$http_upgrade;
            proxy_read_timeout 86400;
        }

        # Static files caching
        location /_next/static/ {
            alias /opt/$APP_NAME/.next/static/;
            expires 1y;
            add_header Cache-Control "public, immutable";
        }

        # Health check
        location /health {
            access_log off;
            return 200 "healthy\n";
            add_header Content-Type text/plain;
        }
    }
}
EOF

# Crear docker-compose de producción
cat > docker-compose.production.yml << EOF
version: '3.8'

services:
  $APP_NAME:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: $APP_NAME
    restart: unless-stopped
    environment:
      - NODE_ENV=production
      - DATABASE_URL=file:./data/dev.db
    volumes:
      - ./data:/app/data
      - ./.env.production:/app/.env.production
    ports:
      - "3000:3000"
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:3000/api/health"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 40s

  nginx:
    image: nginx:alpine
    container_name: ${APP_NAME}-nginx
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./nginx-production.conf:/etc/nginx/nginx.conf
      - /etc/letsencrypt:/etc/letsencrypt:ro
    depends_on:
      - $APP_NAME
    networks:
      - app-network

networks:
  app-network:
    driver: bridge

volumes:
  data:
EOF

# Paso 3: Crear script de instalación remota
print_step "Creando script de instalación remota..."
cat > install-remote.sh << 'EOF'
#!/bin/bash

set -e

# Variables
APP_NAME="sciai-generator"
DOMAIN="$2"

print_message() {
    echo -e "\033[0;32m[INFO]\033[0m $1"
}

print_error() {
    echo -e "\033[0;31m[ERROR]\033[0m $1"
}

# Verificar si es root
if [ "$EUID" -ne 0 ]; then
    print_error "Este script debe ejecutarse como root"
    exit 1
fi

print_message "Iniciando instalación de SciAI Generator..."

# Actualizar sistema
print_message "Actualizando sistema..."
apt update && apt upgrade -y

# Instalar dependencias
print_message "Instalando dependencias..."
apt install -y apt-transport-https ca-certificates curl software-properties-common \
    ufw fail2ban nginx certbot python3-certbot-nginx git

# Instalar Docker
print_message "Instalando Docker..."
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | apt-key add -
add-apt-repository "deb [arch=amd64] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable"
apt update
apt install -y docker-ce docker-ce-cli containerd.io

# Instalar Docker Compose
print_message "Instalando Docker Compose..."
curl -L "https://github.com/docker/compose/releases/download/v2.20.0/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose

# Configurar firewall
print_message "Configurando firewall..."
ufw --force enable
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp

# Configurar fail2ban
print_message "Configurando fail2ban..."
systemctl enable fail2ban
systemctl start fail2ban

# Crear directorio de la aplicación
print_message "Creando directorio de la aplicación..."
mkdir -p /opt/$APP_NAME
cd /opt/$APP_NAME

# Extraer archivos
print_message "Extrayendo archivos..."
tar -xzf /tmp/sciai-deploy.tar.gz

# Configurar permisos
print_message "Configurando permisos..."
chown -R 1001:1001 /opt/$APP_NAME
chmod -R 755 /opt/$APP_NAME

# Generar certificado SSL
print_message "Generando certificado SSL..."
certbot --nginx -d $DOMAIN -d www.$DOMAIN --email admin@$DOMAIN --agree-tos --non-interactive

# Iniciar aplicación
print_message "Iniciando aplicación..."
docker-compose -f docker-compose.production.yml down 2>/dev/null || true
docker-compose -f docker-compose.production.yml up -d --build

# Esperar a que la aplicación esté lista
print_message "Esperando a que la aplicación esté lista..."
sleep 30

# Verificar estado
print_message "Verificando estado de la aplicación..."
if curl -f http://localhost:3000/api/health > /dev/null 2>&1; then
    print_message "Aplicación iniciada correctamente"
else
    print_error "La aplicación no pudo iniciarse correctamente"
    docker-compose -f docker-compose.production.yml logs
    exit 1
fi

# Configurar renovación automática de certificados
print_message "Configurando renovación automática de certificados..."
echo "0 12 * * * /usr/bin/certbot renew --quiet --nginx" | crontab -

# Mostrar información final
print_message "=== Despliegue completado ==="
print_message "Aplicación disponible en: https://$DOMAIN"
print_message "Para ver los logs: docker-compose -f docker-compose.production.yml logs -f"
print_message "Para detener: docker-compose -f docker-compose.production.yml down"
print_message "Para reiniciar: docker-compose -f docker-compose.production.yml restart"
print_message ""
print_warning "Importante:"
echo "1. Configura las API keys en /opt/$APP_NAME/.env.production"
echo "2. Configura las keys de pasarelas de pago en el mismo archivo"
echo "3. Reinicia la aplicación después de configurar las variables: docker-compose -f docker-compose.production.yml restart"
EOF

# Paso 4: Empaquetar archivos para despliegue
print_step "Empaquetando archivos para despliegue..."
tar -czf sciai-deploy.tar.gz \
    Dockerfile \
    docker-compose.production.yml \
    nginx-production.conf \
    package*.json \
    .next \
    prisma \
    src \
    public \
    .env.production \
    --exclude=node_modules \
    --exclude=.git \
    --exclude=*.log \
    --exclude=deploy-vps.sh \
    --exclude=deploy.sh

# Paso 5: Subir archivos al VPS
print_step "Subiendo archivos al VPS..."
scp sciai-deploy.tar.gz root@$SERVER_IP:/tmp/
scp install-remote.sh root@$SERVER_IP:/tmp/

# Paso 6: Ejecutar instalación remota
print_step "Ejecutando instalación remota..."
ssh root@$SERVER_IP "bash /tmp/install-remote.sh $SERVER_IP $DOMAIN"

# Paso 7: Limpiar archivos temporales
print_step "Limpiando archivos temporales..."
rm -f sciai-deploy.tar.gz install-remote.sh nginx-production.conf docker-compose.production.yml .env.production

# Paso 8: Verificar despliegue
print_step "Verificando despliegue..."
sleep 10
if curl -f https://$DOMAIN/health > /dev/null 2>&1; then
    print_message "✅ Despliegue completado exitosamente"
    print_message "🌐 Tu aplicación SciAI Generator está disponible en: https://$DOMAIN"
    print_message ""
    print_warning "⚠️  Pasos importantes post-despliegue:"
    echo "1. Conéctate a tu VPS: ssh root@$SERVER_IP"
    echo "2. Configura las API keys en: nano /opt/$APP_NAME/.env.production"
    echo "3. Reinicia la aplicación: docker-compose -f docker-compose.production.yml restart"
    echo "4. Monitorea los logs: docker-compose -f docker-compose.production.yml logs -f"
else
    print_error "❌ El despliegue pudo haber fallado. Por favor verifica:"
    echo "1. La conexión SSH: ssh root@$SERVER_IP"
    echo "2. Los logs: ssh root@$SERVER_IP 'docker-compose -f docker-compose.production.yml logs'"
    echo "3. El estado de los contenedores: ssh root@$SERVER_IP 'docker-compose -f docker-compose.production.yml ps'"
fi

print_message "🎉 Proceso de despliegue finalizado"