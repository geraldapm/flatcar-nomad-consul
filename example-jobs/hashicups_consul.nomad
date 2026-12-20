variable "datacenters" {
  description = "A list of datacenters in the region which are eligible for task placement."
  type        = list(string)
  default     = ["*"]
}

variable "region" {
  description = "The region where the job should be placed."
  type        = string
  default     = "global"
}

variable "frontend_version" {
  description = "Docker version tag"
  default = "v1.0.3"
}

variable "public_api_version" {
  description = "Docker version tag"
  default = "v0.0.6"
}

variable "payments_version" {
  description = "Docker version tag"
  default = "v0.0.12"
}

variable "product_api_version" {
  description = "Docker version tag"
  default = "v0.0.20"
}

variable "product_api_db_version" {
  description = "Docker version tag"
  default = "v0.0.20"
}

variable "postgres_db" {
  description = "Postgres DB name"
  default = "products"
}

variable "postgres_user" {
  description = "Postgres DB User"
  default = "postgres"
}

variable "postgres_password" {
  description = "Postgres DB Password"
  default = "password"
}

variable "postgres_port" {
  description = "Postgres DB Port"
  default = 5432
}

variable "product_api_port" {
  description = "Product API Port"
  default = 9090
}

variable "frontend_port" {
  description = "Frontend Port"
  default = 3000
}

variable "payments_api_port" {
  description = "Payments API Port"
  default = 8080
}

variable "public_api_port" {
  description = "Public API Port"
  default = 8081
}

variable "nginx_port" {
  description = "Nginx Port"
  default = 80
}

# Begin Job Spec

job "hashicups" {
  type   = "service"
  region = var.region
  datacenters = var.datacenters

  group "hashicups-db" {
    network{
      port "db" { 
        static = var.postgres_port
      }
    }
    task "db" {
      driver = "docker"
      meta {
        service = "database"
      }
      config {
        image   = "hashicorpdemoapp/product-api-db:${var.product_api_db_version}"
        ports = ["db"]
      }
      env {
        POSTGRES_DB       = "products"
        POSTGRES_USER     = "postgres"
        POSTGRES_PASSWORD = "password"
      }
      service {
        name = "hashicups-product-db"
        port = "db"
        provider = "consul"
        check {
          name = "Product DB status check"
          type     = "tcp"
          port     = "db"
          interval = "10s"
          timeout  = "2s"
        }
      }
    }
  }

  group "hashicups-product-api" {
    network{
      port "product-api" {
        static = var.product_api_port
      }
    }
    task "product-api" {
      driver = "docker"
      meta {
        service = "product-api"
      }
      config {
        image   = "hashicorpdemoapp/product-api:${var.product_api_version}"
        ports = ["product-api"]
      }
      template {
        data = <<EOF
{{- $db := service "hashicups-product-db" }}
{{- if $db }}
{{- with index $db 0 }}
DB_CONNECTION="host={{ .Address }} port={{ .Port }} user=${var.postgres_user} password=${var.postgres_password} dbname=${var.postgres_db} sslmode=disable"
{{- end }}
{{- end }}
EOF
        destination = "local/db.env"
        env         = true
      }
      env {
        BIND_ADDRESS = "0.0.0.0:${NOMAD_PORT_product-api}"
      }
      service {
        name = "hashicups-product-api"
        port = "product-api"
        provider = "consul"
        check {
          name = "Product API status check"
          type     = "tcp"
          port     = "product-api"
          interval = "10s"
          timeout  = "2s"
        }
      }
    }
  }

  group "hashicups-payments-api" {
    network{
      port "payments-api" {
        static = var.payments_api_port
      }
    }
    task "payments-api" {
      driver = "docker"
      meta {
        service = "payments-api"
      }
      config {
        image   = "hashicorpdemoapp/payments:${var.payments_version}"
        ports = ["payments-api"]
        mount {
          type   = "bind"
          source = "local/application.properties"
          target = "/application.properties"
        }
      }
      template {
        data = "server.port=${var.payments_api_port}"
        destination = "local/application.properties"
      }
      service {
        name = "hashicups-payments-api"
        port = "payments-api"
        provider = "consul"
        check {
          name = "Payments API status check"
          type     = "tcp"
          port     = "payments-api"
          interval = "10s"
          timeout  = "2s"
        }
      }
    }
  }

  group "hashicups-public-api" {
    network{
      port "public-api" {
        static = var.public_api_port
      }
    }
    task "public-api" {
      driver = "docker"
      meta {
        service = "public-api"
      }
      config {
        image   = "hashicorpdemoapp/public-api:${var.public_api_version}"
        ports = ["public-api"]
      }
      template {
        data = <<EOF
{{- with service "hashicups-product-api" }}
{{- with index . 0 }}
PRODUCT_API_URI="http://{{ .Address }}:{{ .Port }}"
{{- end }}
{{- end }}
{{- with service "hashicups-payments-api" }}
{{- with index . 0 }}
PAYMENT_API_URI="http://{{ .Address }}:{{ .Port }}"
{{- end }}
{{- end }}
      EOF
        destination = "local/env.txt"
        env         = true
      }
      env {
        BIND_ADDRESS = ":${NOMAD_PORT_public-api}"
      }
      service {
        name = "hashicups-public-api"
        port = "public-api"
        provider = "consul"
        check {
          name = "Public API status check"
          type     = "tcp"
          port     = "public-api"
          interval = "10s"
          timeout  = "2s"
        }
      }
    }
  }


  group "hashicups-frontend" {
    network{
      port "frontend" {
        static = var.frontend_port
      }
    }
    task "frontend" {
      driver = "docker"
      meta {
        service = "frontend"
      }
      env {
        NEXT_PUBLIC_PUBLIC_API_URL= "/"
        PORT = "${NOMAD_PORT_frontend}"
      }
      config {
        image   = "hashicorpdemoapp/frontend:${var.frontend_version}"
        ports = ["frontend"]
      }
      service {
        name = "hashicups-frontend"
        port = "frontend"
        provider = "consul"
        check {
          name = "Frontend Web status check"
          type     = "tcp"
          port     = "frontend"
          interval = "10s"
          timeout  = "2s"
        }
      }
    }
  }

  group "hashicups-nginx" {
    network{
      port "nginx" {
        static = var.nginx_port
      }
    }
    task "nginx" {
      driver = "docker"
      meta {
        service = "nginx-reverse-proxy"
      }
      config {
        image = "nginx:alpine"
        ports = ["nginx"]
        mount {
          type   = "bind"
          source = "local/default.conf"
          target = "/etc/nginx/conf.d/default.conf"
        }
      }
      service {
        name = "hashicups-nginx"
        port = "nginx"
        provider = "consul"
        check {
          name = "Nginx Reverse Proxy status check"
          type     = "tcp"
          port     = "nginx"
          interval = "10s"
          timeout  = "2s"
        }
      }
      template {
        data =  <<EOF
proxy_cache_path /var/cache/nginx levels=1:2 keys_zone=STATIC:10m inactive=7d use_temp_path=off;
upstream frontend_upstream {
{{- range service "hashicups-frontend" }}
  server {{ .Address }}:{{ .Port }};
{{- end }}
}
upstream public_api_upstream {
{{- range service "hashicups-public-api" }}
  server {{ .Address }}:{{ .Port }};
{{- end }}
}
server {
  listen {{ env "NOMAD_PORT_nginx" }};
  server_name {{ env "NOMAD_IP_nginx" }};
  server_tokens off;
  gzip on;
  gzip_proxied any;
  gzip_comp_level 4;
  gzip_types text/css application/javascript image/svg+xml;
  proxy_http_version 1.1;
  proxy_set_header Upgrade $http_upgrade;
  proxy_set_header Connection 'upgrade';
  proxy_set_header Host $host;
  proxy_cache_bypass $http_upgrade;
  location /_next/static {
    proxy_cache STATIC;
    proxy_pass http://frontend_upstream;
    # For testing cache - remove before deploying to production
    add_header X-Cache-Status $upstream_cache_status;
  }
  location /static {
    proxy_cache STATIC;
    proxy_ignore_headers Cache-Control;
    proxy_cache_valid 60m;
    proxy_pass http://frontend_upstream;
    # For testing cache - remove before deploying to production
    add_header X-Cache-Status $upstream_cache_status;
  }
  location / {
    proxy_pass http://frontend_upstream;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection 'upgrade';
    proxy_set_header Host $host;
    proxy_cache_bypass $http_upgrade;
  }
  location /api {
    proxy_pass http://public_api_upstream;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  }
}
        EOF
        destination = "local/default.conf"
      }
    }
  }
}