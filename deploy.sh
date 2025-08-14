#!/bin/bash

# Script de despliegue para SciAI Generator en VPS Contabo
# Este script automatiza todo el proceso de despliegue

set -e

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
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

# Verificar si estamos en el directorio correcto
if [ ! -f "package.json" ]; then
    print_error "Por favor ejecuta este script desde el directorio raíz del proyecto"
    exit 1
fi

# Configuración
SERVER_IP="TU_IP_DEL_VPS"
SERVER_USER="root"
DOMAIN="tudominio.com"  # Cambia esto por tu dominio
APP_NAME="sciai-generator"

print_message "Iniciando despliegue de SciAI Generator..."

# 1. Construir la aplicación
print_message "Construyendo la aplicación..."
npm run build

# 2. Crear directorios necesarios
print_message "Creando directorios necesarios..."
mkdir -p ssl data

# 3. Generar certificado SSL auto-firmado (para desarrollo/testing)
print_message "Generando certificado SSL..."
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout ssl/key.pem \
    -out ssl/cert.pem \
    -subj "/C=ES/ST=Madrid/L=Madrid/O=SciAI/CN=$DOMAIN"

# 4. Preparar archivos para despliegue
print_message "Preparando archivos para despliegue..."
tar -czf sciai-deploy.tar.gz \
    Dockerfile \
    docker-compose.yml \
    nginx.conf \
    package*.json \
    .next \
    prisma \
    src \
    public \
    ssl \
    --exclude=node_modules \
    --exclude=.git \
    --exclude=*.log

# 5. Crear script de instalación remota
cat > install-remote.sh << 'EOF'
#!/bin/bash

# Script de instalación remota en VPS
set -e

APP_NAME="sciai-generator"
DOMAIN="tudominio.com"

# Actualizar sistema
apt update && apt upgrade -y

# Instalar Docker y Docker Compose
apt install -y apt-transport-https ca-certificates curl software-properties-common
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | apt-key add -
add-apt-repository "deb [arch=amd64] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable"
apt update
apt install -y docker-ce docker-ce-cli containerd.io

# Instalar Docker Compose
curl -L "https://github.com/docker/compose/releases/download/v2.20.0/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose

# Crear directorio de la aplicación
mkdir -p /opt/$APP_NAME
cd /opt/$APP_NAME

# Extraer archivos
tar -xzf /tmp/sciai-deploy.tar.gz

# Configurar permisos
chown -R 1001:1001 /opt/$APP_NAME
chmod -R 755 /opt/$APP_NAME

# Iniciar aplicación
docker-compose down 2>/dev/null || true
docker-compose up -d --build

# Configurar firewall (ufw)
ufw --force enable
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp

# Mostrar estado
echo "=== Despliegue completado ==="
echo "Aplicación disponible en: https://$DOMAIN"
echo "Para ver los logs: docker-compose logs -f"
echo "Para detener: docker-compose down"
EOF

# 6. Subir archivos al VPS
print_message "Subiendo archivos al VPS..."
scp sciai-deploy.tar.gz $SERVER_USER@$SERVER_IP:/tmp/
scp install-remote.sh $SERVER_USER@$SERVER_IP:/tmp/

# 7. Ejecutar instalación remota
print_message "Ejecutando instalación remota..."
ssh $SERVER_USER@$SERVER_IP "bash /tmp/install-remote.sh"

# 8. Limpiar archivos temporales
print_message "Limpiando archivos temporales..."
rm -f sciai-deploy.tar.gz install-remote.sh

print_message "¡Despliegue completado!"
print_message "Tu aplicación SciAI Generator está disponible en: https://$DOMAIN"
print_warning "No olvides:"
echo "  1. Configurar tu dominio para apuntar a la IP: $SERVER_IP"
echo "  2. Reemplazar el certificado SSL auto-firmado por uno real de Let's Encrypt"
echo "  3. Configurar las variables de entorno necesarias en el VPS"