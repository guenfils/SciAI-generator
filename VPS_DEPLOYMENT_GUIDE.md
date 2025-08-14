# Guía de Despliegue de SciAI Generator en VPS Contabo

## Requisitos Previos

1. **VPS Contabo** con Ubuntu 20.04 o superior
2. **Dominio** apuntando a tu VPS
3. **Acceso SSH** al VPS como root
4. **Git** instalado en tu máquina local

## Paso 1: Preparar el VPS

### 1.1 Conectarse al VPS
```bash
ssh root@TU_IP_DEL_VPS
```

### 1.2 Actualizar el sistema
```bash
apt update && apt upgrade -y
```

### 1.3 Crear usuario no root (recomendado)
```bash
adduser sciai
usermod -aG sudo sciai
```

### 1.4 Configurar firewall básico
```bash
ufw --force enable
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
```

## Paso 2: Instalar Docker y Docker Compose

### 2.1 Instalar Docker
```bash
apt install -y apt-transport-https ca-certificates curl software-properties-common
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | apt-key add -
add-apt-repository "deb [arch=amd64] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable"
apt update
apt install -y docker-ce docker-ce-cli containerd.io
```

### 2.2 Instalar Docker Compose
```bash
curl -L "https://github.com/docker/compose/releases/download/v2.20.0/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose
```

### 2.3 Verificar instalación
```bash
docker --version
docker-compose --version
```

## Paso 3: Configurar Dominio y SSL

### 3.1 Configurar DNS
Asegúrate de que tu dominio apunte a la IP de tu VPS:
- Registro A: `tudominio.com` → `TU_IP_DEL_VPS`
- Registro A: `www.tudominio.com` → `TU_IP_DEL_VPS`

### 3.2 Instalar Certbot para SSL
```bash
apt install -y certbot python3-certbot-nginx
```

### 3.3 Generar certificado SSL
```bash
certbot --nginx -d tudominio.com -d www.tudominio.com
```

## Paso 4: Desplegar la Aplicación

### 4.1 Clonar el repositorio
```bash
cd /opt
git clone TU_REPOSITORIO_GIT sciai-generator
cd sciai-generator
```

### 4.2 Configurar variables de entorno
```bash
cp .env.example .env
nano .env
```

Configura las siguientes variables:
```env
DATABASE_URL="file:./dev.db"
NEXTAUTH_SECRET="genera-una-clave-segura-aqui"
NEXTAUTH_URL="https://tudominio.com"

# API Keys de los modelos de IA
OPENAI_API_KEY="tu-api-key-de-openai"
ANTHROPIC_API_KEY="tu-api-key-de-anthropic"
GOOGLE_AI_API_KEY="tu-api-key-de-google"
# ... etc

# Keys de pasarelas de pago
STRIPE_SECRET_KEY="tu-stripe-secret-key"
STRIPE_PUBLISHABLE_KEY="tu-stripe-publishable-key"
PAYPAL_CLIENT_ID="tu-paypal-client-id"
PAYPAL_CLIENT_SECRET="tu-paypal-client-secret"
```

### 4.3 Crear directorios necesarios
```bash
mkdir -p ssl data
```

### 4.4 Generar base de datos
```bash
npm install
npx prisma generate
npx prisma db push
```

### 4.5 Construir y ejecutar con Docker
```bash
docker-compose down 2>/dev/null || true
docker-compose up -d --build
```

## Paso 5: Configurar Nginx

### 5.1 Crear configuración de Nginx
```bash
nano /etc/nginx/sites-available/sciai-generator
```

Pega la siguiente configuración:
```nginx
server {
    listen 80;
    server_name tudominio.com www.tudominio.com;
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name tudominio.com www.tudominio.com;

    ssl_certificate /etc/letsencrypt/live/tudominio.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/tudominio.com/privkey.pem;

    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    location / {
        proxy_pass http://localhost:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
    }

    location /_next/static/ {
        alias /opt/sciai-generator/.next/static/;
        expires 1y;
        add_header Cache-Control "public, immutable";
    }
}
```

### 5.2 Habilitar el sitio
```bash
ln -s /etc/nginx/sites-available/sciai-generator /etc/nginx/sites-enabled/
nginx -t
systemctl restart nginx
```

## Paso 6: Configurar SSL con Let's Encrypt

### 6.1 Generar certificado
```bash
certbot --nginx -d tudominio.com -d www.tudominio.com
```

### 6.2 Configurar renovación automática
```bash
crontab -e
```

Añade la siguiente línea:
```bash
0 12 * * * /usr/bin/certbot renew --quiet
```

## Paso 7: Configurar Monitoreo y Logs

### 7.1 Verificar estado de los contenedores
```bash
docker-compose ps
docker-compose logs -f
```

### 7.2 Configurar logrotate
```bash
nano /etc/logrotate.d/sciai-generator
```

Añade:
```
/opt/sciai-generator/logs/*.log {
    daily
    missingok
    rotate 7
    compress
    delaycompress
    notifempty
    create 644 sciai sciai
}
```

## Paso 8: Seguridad Adicional

### 8.1 Configurar fail2ban
```bash
apt install -y fail2ban
systemctl enable fail2ban
systemctl start fail2ban
```

### 8.2 Configurar SSH seguro
```bash
nano /etc/ssh/sshd_config
```

Asegúrate de tener:
```
PermitRootLogin no
PasswordAuthentication no
Port 22
```

```bash
systemctl restart sshd
```

### 8.3 Configurar firewall avanzado
```bash
ufw deny incoming
ufw allow out 22,80,443
ufw allow in 22,80,443
```

## Paso 9: Mantenimiento

### 9.1 Actualizar la aplicación
```bash
cd /opt/sciai-generator
git pull origin main
docker-compose down
docker-compose up -d --build
```

### 9.2 Respaldar base de datos
```bash
docker exec sciai-app sqlite3 data/dev.db ".backup /backups/sciai-$(date +%Y%m%d).db"
```

### 9.3 Monitorear recursos
```bash
htop
docker stats
```

## Solución de Problemas Comunes

### 1. La aplicación no inicia
```bash
docker-compose logs sciai-app
```

### 2. Problemas de SSL
```bash
nginx -t
certbot certificates
```

### 3. Problemas de base de datos
```bash
docker exec sciai-app npx prisma db push
```

### 4. Problemas de permisos
```bash
chown -R 1001:1001 /opt/sciai-generator
chmod -R 755 /opt/sciai-generator
```

### 5. Reiniciar servicios
```bash
docker-compose restart
systemctl restart nginx
```

## Contacto y Soporte

Si encuentras problemas durante el despliegue, verifica:
1. Los logs de Docker: `docker-compose logs`
2. La configuración de Nginx: `nginx -t`
3. Los certificados SSL: `certbot certificates`
4. El firewall: `ufw status`

Para soporte adicional, revisa la documentación oficial de:
- [Docker](https://docs.docker.com/)
- [Nginx](https://nginx.org/en/docs/)
- [Let's Encrypt](https://certbot.eff.org/docs/)
- [Next.js](https://nextjs.org/docs)