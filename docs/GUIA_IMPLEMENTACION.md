# Guía de implementación: migración a Kubernetes (K3s)

Esta guía te lleva de cero a la entrega del 30/11: preparas tus dos computadoras, subes el kit de archivos ya hecho a un repo nuevo y ejecutas cada fase de `PLATFORM-MIGRATION-PLAN.md` sobre un cluster K3s de 3 nodos.

Asume que nunca has usado Kubernetes, GitHub Actions ni Terraform. Cada paso dice **dónde** se hace, **cómo** se pega, **cómo compruebas** que salió bien y **qué hacer si falla**.

**El kit (`kit-k8s.zip`, versión del 27/11)** trae unos 180 archivos ya probados: la API y el worker nuevos (con `/healthz`, `/readyz`, RabbitMQ y OpenTelemetry), las imágenes, OpenTofu, los manifiestos de Kubernetes y Flux, los workflows de GitHub Actions, la observabilidad, la seguridad, los scripts de pruebas y la documentación base. Dentro viene esta misma guía en `docs/GUIA_IMPLEMENTACION.md`.

Cuando algo no coincida con lo que dice la guía, copia el comando y toda su salida y pégamelos en el chat.

## Dónde vas y qué cambió (27/11)

**Ya hiciste** las Partes 0 a 3.4: datos de red, laptop preparada y las 2 VM instaladas. **Sigues en 3.5** (que la PC no se duerma). Antes, haz 0.6 (la función de evidencia) y toma la evidencia de lo que ya hiciste (abajo). Desde 3.5, cada paso trae una línea **Evidencia** que dice qué capturar y con qué nombre.

**El repositorio nuevo todavía no lo crees.** No hay que crearlo en GitHub antes: en la Parte 5 la laptop lo arma (5.4) y lo sube (5.8) con `gh repo create`, que también lo crea en GitHub. Si lo creas a mano antes, ese comando falla porque el nombre ya existe (5.8 dice cómo resolverlo). Qué lleva y quién sube cada cosa: 14.5.

**Descarga el kit nuevo** (`kit-k8s.zip` del 27/11, en el chat). Si ya habías bajado el anterior, bórralo: `rm -f ~/Descargas/kit-k8s.zip ~/Downloads/kit-k8s.zip`.

**Qué cambió**, tomado del repo de tu compañero (lo que él sí corrió en un CI real y lo que le falló al ejecutar):

| Cambio | Por qué |
| --- | --- |
| Imágenes base con versión exacta (`node:22.23.5-alpine3.24` y la oficial `nginx:1.30.8-alpine-otel`) y sin `npm` en la imagen final | Esas etiquetas ya pasaron por un CI real; Trivy encontraba vulnerabilidades HIGH dentro de npm |
| Trivy fijado por commit (`v0.36.0`) | Los tags viejos de esa acción se movieron y se borraron |
| Prueba de arranque de cada imagen en CI | Detecta una imagen que no arranca antes de que llegue al cluster |
| Sondas (probes) con 3 a 5 s de espera | Con 1 a 2 s, bajo carga los pods se reiniciaban solos |
| Paso nuevo 6.5: el estado de OpenTofu dentro del cluster, con candado | Cumple "remote state with locking" del plan |
| `docs/PLAN-ESTADO.md` y `docs/evidencias/README.md` | Cada punto del plan con su archivo y su evidencia, ya llenos |
| Los scripts de resiliencia y de reseñas guardan su resumen en `perf/results/` | La evidencia de cada prueba queda sola |
| Apéndice C: cómo explicarle al profe dónde están los nodos | El requisito de "un nodo en cada computadora" |

Su cluster terminó en k3d en una sola computadora (1 server + 1 agent), y al apagar un nodo la tienda dejó de responder: con 2 nodos, uno siempre tiene la mayoría de alguna base. El tuyo tiene 3 nodos reales con una réplica de cada base por nodo, así que la prueba de pérdida de nodo (13.3) es el punto fuerte de tu entrega.

**Evidencia de lo que ya hiciste** (después de 0.6):

1. **Dónde: PC.** Abre el Administrador de Hyper-V (o VirtualBox) con las 2 VM encendidas, que se vean nombre, estado, memoria y CPU. Windows + Shift + S y guárdala como `03a-vms.png` (0.6 dice cómo pasarla a la laptop). **Obligatoria.**
2. **Dónde: LAPTOP. Pegar: una línea a la vez.** **Recomendada.**

```bash
ev 01a-red bash -c 'ip -4 -br addr; ip route | grep default; cat ~/.config/store-lab/lab.env'
ev 02a-herramientas bash -c 'for c in "tofu version" "kubectl version --client" "flux --version" "helm version --short" "sops --version" "age --version" "gh --version"; do echo "== $c"; $c 2>&1 | head -1; done'
```

**Manda hoy el mensaje al profe** (Apéndice C), para tener su respuesta antes del 30/11.

## Parte 0. Cómo leer esta guía

### 0.1 Etiquetas

Cada bloque de comandos lleva estas marcas:

| Marca | Significa |
| --- | --- |
| **Dónde: LAPTOP** | Terminal de la laptop CachyOS, **dentro de bash** (ver 0.2). |
| **Dónde: PC (PowerShell admin)** | En Windows: menú Inicio, escribe `PowerShell`, clic derecho en "Windows PowerShell", "Ejecutar como administrador". |
| **Dónde: VM1 / VM2** | Dentro de una máquina virtual de la PC, normalmente por SSH desde la laptop. |
| **Dónde: NAVEGADOR** | Firefox (en la laptop o en la PC). |
| **Pegar: bloque completo** | Copia todo el recuadro y pégalo de una vez; se ejecuta solo. |
| **Pegar: una línea a la vez** | Pega una línea, presiona Enter, espera a que termine y lee el resultado antes de la siguiente. |
| **Comprueba** | Lo que debes ver. Si ves otra cosa, no sigas: ve a "Si falla". |

Cuando algo no coincida, copia el comando y **toda** su salida y pégamelos.

### 0.2 Usa bash, no fish

La terminal de tu laptop abre **fish**, y fish no entiende varios comandos de esta guía (`<<EOF`, `export VAR=...` dentro de bloques, `$(...)` en algunas versiones). Cada vez que abras una terminal para este proyecto, escribe primero:

```bash
bash
```

El símbolo del prompt cambia (normalmente a algo como `[alekseil@... ~]$`). Para salir de bash: `exit`. Todo lo que diga **Dónde: LAPTOP** se pega en bash.

### 0.3 Qué vas a construir

- **3 nodos** de Kubernetes (K3s), los 3 como servidores con etcd (si se cae uno, el cluster sigue):
  - `k3s-vm1` y `k3s-vm2`: máquinas virtuales Ubuntu en tu PC (por cable).
  - `k3s-laptop`: tu laptop CachyOS (por Wi-Fi).
- La laptop es además la **máquina de control**: desde ella corres OpenTofu, kubectl, flux y git.
- **GitHub** guarda el código; **GitHub Actions** construye y firma las imágenes; **Flux** instala todo en el cluster leyendo el repo.

Así el cluster abarca las 2 computadoras que usas (la PC y la laptop). El profe pidió un nodo en cada computadora del equipo; la Mac de Emiliano no tiene nodo porque sus 8 GB no alcanzan, y cómo explicárselo está en el Apéndice C. Emiliano puede correr el Nagios externo desde su Mac (10.3).

### 0.4 Calendario sugerido

| Día | Partes | Tiempo aproximado |
| --- | --- | --- |
| Vie 27 (hoy) | 0.6, evidencia de lo hecho, 3.5, 4, 5 | 2 a 3 h |
| Sáb 28 | 6, 7, 8, 9 | 5 a 6 h (mucho es esperar) |
| Dom 29 | 10, 11, 12, 13 | 6 a 8 h |
| Lun 30 | 14 (documentos, evidencia, PDF) y entrega | 2 a 3 h |

Si un día se atrasa, prioriza en este orden: 6, 7, 8 (cluster funcionando), 13 (resultados), 14 (documentación), luego 9 a 12.

### 0.5 Memoria: el límite real

| Máquina | RAM | Para qué |
| --- | --- | --- |
| PC | 32 GB | 2 VM de 10 GB cada una (quedan \~12 GB para Windows) |
| Laptop | 16 GB | Nodo K3s + control (\~10 GB para el cluster) |

Mientras el cluster corra: en la PC cierra Docker Desktop (salvo en la Parte 10) y juegos; en la laptop cierra el navegador cuando no lo uses. Wazuh (Parte 12) es opcional porque pide \~4 GB extra.

### 0.6 Evidencia: cómo tomarla y dónde guardarla

Solo vas a llevar la laptop a la universidad, así que todo lo que pase en la PC tiene que quedar en capturas, salidas de terminal y videos. Cada paso desde 3.5 dice:

| Marca | Significa |
| --- | --- |
| **Evidencia (obligatoria)** | Va en la documentación sí o sí. |
| **Evidencia (recomendada)** | Mejora la entrega; tómala si puedes. |
| **Evidencia (opcional)** | Solo si te sobra tiempo. |
| **Evidencia: no hace falta** | Paso interno; no hay nada que mostrar. |

Todo se guarda en la carpeta `~/evidencias-k8s/` de la laptop, con el nombre que indica cada paso (ej. `06b-nodos.txt`). En la Parte 14 se copia al repo, en `docs/evidencias/`, donde el kit ya trae el índice (`docs/evidencias/README.md`).

**1. Función `ev` para guardar salidas de terminal.** Un `.txt` vale más que una captura: se puede buscar y no se ve borroso. **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
mkdir -p ~/evidencias-k8s/pc
cat > ~/.config/store-lab/evidencia.sh <<'EVSH'
# ev NOMBRE comando...  -> muestra la salida y la guarda en ~/evidencias-k8s/NOMBRE.txt
ev() {
  local name="$1"; shift
  local out="$HOME/evidencias-k8s/$name.txt"
  { printf '# %s | equipo: %s | usuario: %s\n$ %s\n\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$(hostname)" "$(whoami)" "$*"
    "$@" 2>&1; } | tee "$out"
  echo ">> evidencia guardada: $out"
}
EVSH
grep -q store-lab/evidencia.sh ~/.bashrc || echo 'source ~/.config/store-lab/evidencia.sh' >> ~/.bashrc
source ~/.config/store-lab/evidencia.sh
ev 00-prueba echo "la evidencia funciona"
```

**Comprueba**: la última línea dice `>> evidencia guardada: /home/alekseil/evidencias-k8s/00-prueba.txt`. Uso: `ev NOMBRE comando`. Si el comando lleva `|`, `&&`, `;` o variables, envélvelo en `bash -c '...'` como en los pasos de la guía. No lo uses con comandos que se quedan corriendo (`--watch`, `-w`).

**2. Capturas y video en la laptop (Hyprland).** **Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
command -v grim slurp wf-recorder ffmpeg
grep -n -i -E 'screenshot|grim|record' ~/.config/hypr/variables.lua ~/.config/caelestia/hypr-vars.lua 2>/dev/null | head
```

La primera línea debe imprimir 4 rutas. Si falta alguna: `sudo pacman -S --needed grim slurp wf-recorder ffmpeg`. La segunda muestra si tu Caelestia ya tiene un atajo de captura; si lo tiene, puedes usarlo y renombrar el archivo.

- Captura de una zona: `grim -g "$(slurp)" ~/evidencias-k8s/08c-tienda-https.png` y arrastra el mouse sobre la zona.
- Video de una zona: `wf-recorder -g "$(slurp)" -f ~/evidencias-k8s/09-ciclo-gitops.mp4`. Sin `-g "$(slurp)"` graba la pantalla completa. Para detener: Ctrl+C en esa terminal.
- Si un video pasa de 50 MB: `ffmpeg -i entrada.mp4 -vcodec libx264 -crf 28 -preset veryfast salida.mp4`.

**3. Capturas y video en la PC (Windows 11).**

- Captura: Windows + Shift + S y elige la zona. Se guarda sola en `Imágenes\Capturas de pantalla`. Renómbrala con el ID del paso (ej. `03a-vms.png`).
- Video: abre **Recortes**, elige el ícono de video, **Nuevo**, selecciona la zona y **Iniciar**. Se guarda en `Videos\Grabaciones de pantalla`.

**4. Pasar lo de la PC a la laptop.** **Dónde: PC (PowerShell, sin admin). Pegar: una línea a la vez.** Cambia `192.168.1.11` por la IP de tu laptop.

```powershell
scp "$env:USERPROFILE\Pictures\Screenshots\*.png" alekseil@192.168.1.11:~/evidencias-k8s/pc/
scp "$env:USERPROFILE\Videos\Screen Recordings\*.mp4" alekseil@192.168.1.11:~/evidencias-k8s/pc/
```

Pide la contraseña de la laptop. **Comprueba** en la laptop: `ls ~/evidencias-k8s/pc`.

**Si falla**: `No such file or directory` en la PC: abre la carpeta en el Explorador (Imágenes, Capturas de pantalla), haz clic en la barra de dirección, copia la ruta real (a veces está dentro de `OneDrive`) y úsala en lugar de la del comando. `Connection timed out`: en la laptop, `sudo ufw allow from $LAN_CIDR to any port 22 proto tcp`.

**5. Lo que nunca debe salir en una evidencia**: el token de GitHub (`ghp_...`) y el contenido de `~/.config/sops/age/keys.txt`, `~/.config/store-lab/passwords.env` o `token.env`. Los comandos de esta guía no los muestran; si alguno lo hace, no lo guardes.

## Parte 1. Datos de tu red (30 min)

Kubernetes necesita que cada nodo tenga una **IP fija**, y MetalLB necesita **3 IPs libres** para la IP virtual de la tienda. Aquí las eliges y las guardas en un archivo para que los comandos siguientes las usen solos.

### 1.1 Datos desde la laptop

**Dónde: LAPTOP. Pegar: bloque completo.**

```bash
echo "== Interfaces e IPs"; ip -4 -br addr
echo "== Puerta de enlace"; ip route | grep default
echo "== Conexion activa"; nmcli -t -f NAME,DEVICE,TYPE connection show --active
echo "== DNS"; grep nameserver /etc/resolv.conf
```

**Comprueba** y anota:

- La línea del Wi-Fi en "Interfaces e IPs" (se llama `wlan0` o empieza con `wlp`). Ejemplo: `wlan0  UP  192.168.1.11/24`. La IP es `192.168.1.11`, el `/24` es la máscara y el nombre `wlan0` es la **interfaz Wi-Fi**.
- "Puerta de enlace": `default via 192.168.1.254 dev wlan0`. El número después de `via` es tu **gateway** (el router).
- "Conexión activa": la línea con `802-11-wireless` es el **nombre de tu conexión Wi-Fi** (normalmente el nombre de tu red).

### 1.2 Datos desde la PC

**Dónde: PC (PowerShell admin). Pegar: una línea a la vez.**

```powershell
ipconfig /all
```

**Comprueba**: busca el bloque "Adaptador de Ethernet Ethernet" (no el Wi-Fi ni los "vEthernet"). Anota "Dirección IPv4", "Máscara de subred", "Puerta de enlace predeterminada" y "Servidores DNS". La puerta de enlace debe ser la misma que viste en la laptop. Si es distinta, la PC y la laptop están en redes diferentes y hay que arreglarlo antes de seguir (dímelo).

### 1.3 Elegir las IPs fijas

Necesitas 6 IPs de tu red (en el ejemplo `192.168.1.x`):

| Para qué | Ejemplo |
| --- | --- |
| Laptop | 192.168.1.11 (la que ya tiene) |
| VM1 | 192.168.1.201 |
| VM2 | 192.168.1.202 |
| IP virtual de la tienda (MetalLB) | 192.168.1.240 |
| Reserva MetalLB | 192.168.1.241 y 192.168.1.242 |

Lo ideal es que estén **fuera del rango DHCP** del router (el rango que el router reparte solo). Para verlo:

1. **Dónde: NAVEGADOR.** Abre `http://` + la IP del gateway (ej. `http://192.168.1.254`). El usuario y contraseña suelen estar en una etiqueta debajo del router.
2. Busca una sección llamada "LAN", "DHCP" o "Red local". Anota "IP inicial" e "IP final" del DHCP (ej. `192.168.1.64` a `192.168.1.199`).
3. Elige las IPs de la tabla fuera de ese rango. Si el router lo permite, crea una **reserva DHCP** para la laptop (por su dirección MAC) con su IP actual.

Si no puedes entrar al router, usa números altos (200 en adelante) y comprueba que nadie los use:

**Dónde: LAPTOP. Pegar: bloque completo** (cambia `192.168.1` si tu red es otra).

```bash
for n in 201 202 240 241 242; do
  if ping -c1 -W1 192.168.1.$n >/dev/null 2>&1; then echo "192.168.1.$n OCUPADA, elige otra"; else echo "192.168.1.$n libre"; fi
done
```

### 1.4 Guardar los datos en un archivo

Este archivo hace que todos los comandos de la guía usen tus valores sin que tengas que editarlos.

**Dónde: LAPTOP. Pegar: bloque completo**, pero **antes** cambia cada valor marcado con `<--` por el tuyo (pega el bloque en un editor de texto, edítalo y luego pégalo en la terminal).

```bash
mkdir -p ~/.config/store-lab
cat > ~/.config/store-lab/lab.env <<'LABENV'
export LAN_CIDR=192.168.1.0/24              # <-- tu red
export GATEWAY=192.168.1.254                # <-- tu puerta de enlace
export DNS1=192.168.1.254                   # <-- tu DNS (si no sabes, el gateway)
export WIFI_CONN="NombreDeTuRed"            # <-- nombre de la conexion Wi-Fi (1.1)
export WIFI_IFACE=wlan0                     # <-- interfaz Wi-Fi (1.1)
export IP_LAPTOP=192.168.1.11               # <--
export IP_VM1=192.168.1.201                 # <--
export IP_VM2=192.168.1.202                 # <--
export IP_VIP=192.168.1.240                 # <-- IP virtual de la tienda
export METALLB_RANGE=192.168.1.240-192.168.1.242   # <--
export LAPTOP_USER=alekseil
export VM_USER=alexis
export GH_USER=Alex1sCastillo               # <-- tu usuario de GitHub
export GH_REPO=distributedsystems-k8s
export REPO_DIR=$HOME/distributedsystems-k8s
export KUBECONFIG=$HOME/.kube/k3s-lab.yaml
LABENV
grep -q store-lab/lab.env ~/.bashrc || echo 'source ~/.config/store-lab/lab.env' >> ~/.bashrc
source ~/.config/store-lab/lab.env
echo "VM1=$IP_VM1 VM2=$IP_VM2 LAPTOP=$IP_LAPTOP VIP=$IP_VIP"
```

**Comprueba**: la última línea muestra tus IPs. Desde ahora, cada bash nuevo carga estos valores solo.

**Si falla**: si después ves IPs de ejemplo que no son las tuyas, edita el archivo con `nano ~/.config/store-lab/lab.env`, guarda (Ctrl+O, Enter, Ctrl+X) y ejecuta `source ~/.config/store-lab/lab.env`.

### 1.5 IP fija para la laptop

Si hiciste la reserva DHCP en el router, sáltate este paso. Si no:

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
sudo nmcli connection modify "$WIFI_CONN" ipv4.method manual ipv4.addresses "$IP_LAPTOP/24" ipv4.gateway "$GATEWAY" ipv4.dns "$DNS1 1.1.1.1"
sudo nmcli connection up "$WIFI_CONN"
ip -4 -br addr show "$WIFI_IFACE"; ping -c3 1.1.1.1
```

**Comprueba**: aparece tu IP fija y el ping a `1.1.1.1` responde.

**Si falla** (te quedas sin internet): vuelve a automático con `sudo nmcli connection modify "$WIFI_CONN" ipv4.method auto ipv4.addresses "" ipv4.gateway "" ipv4.dns ""` y `sudo nmcli connection up "$WIFI_CONN"`, y avísame.

## Parte 2. Preparar la laptop (45 min)

### 2.1 Instalar las herramientas

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
sudo pacman -S --needed git openssh opentofu kubectl helm kustomize sops age k9s jq github-cli bc unzip rsync cosign
curl -s https://fluxcd.io/install.sh | sudo bash
```

**Comprueba**: **Pegar: bloque completo.**

```bash
for c in "git --version" "tofu version" "kubectl version --client" "flux --version" "helm version --short" "sops --version" "age --version" "gh --version" "jq --version"; do
  printf '%-28s ' "$c"; $c 2>&1 | head -1
done
```

Cada línea debe mostrar una versión. Ninguna debe decir `command not found`.

**Si falla**:

- `error: target not found: <paquete>`: quita ese paquete de la línea y vuelve a correrla; dime cuál fue. (`cosign` solo se usa en la Parte 12; si no existe, ignóralo.)
- `flux: command not found` después del script: cierra y abre bash, o ejecuta `ls /usr/local/bin/flux`.

### 2.2 sudo sin contraseña (lo necesita OpenTofu)

OpenTofu entra por SSH a cada nodo y ejecuta comandos con `sudo`. Si sudo pide contraseña, se queda colgado. Esto solo afecta a tu usuario en esta laptop.

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
echo "$LAPTOP_USER ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/90-k3s-lab
sudo chmod 440 /etc/sudoers.d/90-k3s-lab
sudo visudo -c
```

**Comprueba**: la última línea dice `/etc/sudoers: parsed OK` y `/etc/sudoers.d/90-k3s-lab: parsed OK`.

**Si falla**: si dice error de sintaxis, borra el archivo con `sudo rm /etc/sudoers.d/90-k3s-lab` y repite.

### 2.3 Llave SSH del laboratorio

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
ssh-keygen -t ed25519 -C "k3s-lab" -f ~/.ssh/k3s_lab -N ""
sudo systemctl enable --now sshd
ssh-copy-id -i ~/.ssh/k3s_lab.pub "$LAPTOP_USER@$IP_LAPTOP"
ssh -i ~/.ssh/k3s_lab "$LAPTOP_USER@$IP_LAPTOP" 'sudo -n true && echo SSH-Y-SUDO-OK'
```

La tercera línea pregunta `Are you sure you want to continue connecting (yes/no)?`: escribe `yes`. Luego pide tu contraseña de la laptop (la de iniciar sesión).

**Comprueba**: la última línea imprime `SSH-Y-SUDO-OK` sin pedir contraseña.

**Si falla**:

- `Connection refused`: `sudo systemctl status sshd` debe decir `active (running)`.
- `Connection timed out`: el firewall. Ejecuta `sudo ufw allow from $LAN_CIDR to any port 22 proto tcp` y repite.
- Pide contraseña en el último comando: el `ssh-copy-id` no funcionó; repítelo.

### 2.4 Evitar que la laptop se duerma y que el Wi-Fi ahorre energía

Si la laptop se suspende, el nodo desaparece del cluster. Abre **una terminal aparte solo para esto** y déjala abierta mientras trabajes con el cluster:

**Dónde: LAPTOP (terminal aparte, dentro de bash). Pegar: una línea a la vez.**

```bash
sudo nmcli connection modify "$WIFI_CONN" 802-11-wireless.powersave 2
systemd-inhibit --what=sleep:idle:handle-lid-switch --why="nodo K3s" sleep infinity
```

**Comprueba**: la segunda línea se queda "colgada" (es lo correcto). Mientras esté así, cerrar la tapa no suspende. Para quitarlo: Ctrl+C. Mantén la laptop conectada a la corriente.

### 2.5 Apagar el sistema anterior y liberar memoria

El sistema de Compose usa los puertos 80 y 8088 y mucha RAM. K3s no usa Docker.

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
cd ~/distributedsystems-emiliano && docker compose down; cd ~
sudo systemctl disable --now docker.service docker.socket
free -h
```

**Comprueba**: `docker compose down` termina con contenedores "Removed" (o no había nada) y `free -h` muestra más memoria "disponible". Docker se puede volver a encender cuando quieras con `sudo systemctl enable --now docker`.

## Parte 3. Las dos máquinas virtuales en la PC (1.5 a 2 h)

### 3.1 Comprobaciones previas en la PC

**Dónde: PC (PowerShell admin). Pegar: una línea a la vez.**

```powershell
(Get-CimInstance Win32_OperatingSystem).Caption
(Get-CimInstance Win32_Processor).VirtualizationFirmwareEnabled
Get-PSDrive C | Select-Object Used,Free
Get-NetAdapter | Where-Object Status -eq Up | Select-Object Name,InterfaceDescription,LinkSpeed
```

**Comprueba**:

1. La primera línea dice "Microsoft Windows 11 **Pro**" o "Microsoft Windows 11 **Home**". Anótalo: decide si usas Hyper-V (Pro) o VirtualBox (Home) en 3.3.
2. La segunda dice `True`. Si dice `False`, hay que activar la virtualización en el BIOS: reinicia, entra al BIOS (tecla Supr o F2 al arrancar), busca "SVM Mode" (en Advanced o en Overclocking/CPU) y ponlo en "Enabled". Si ya usabas Docker Desktop, ya está activa.
3. En `Free` debe haber al menos 130 GB (130000000000 bytes).
4. Anota el `Name` del adaptador por cable (normalmente `Ethernet`). Lo usarás en 3.3.

### 3.2 Descargar Ubuntu Server

**Dónde: NAVEGADOR en la PC.** Entra a `https://ubuntu.com/download/server` y descarga **Ubuntu Server 24.04 LTS** (archivo `ubuntu-24.04.x-live-server-amd64.iso`, unos 3 GB). Si la página solo ofrece 26.04 LTS, usa esa: sirve igual.

**Dónde: PC (PowerShell admin). Pegar: una línea a la vez.**

```powershell
New-Item -ItemType Directory -Force C:\ISO, C:\VMs
Move-Item "$env:USERPROFILE\Downloads\ubuntu-*-live-server-amd64.iso" C:\ISO\ubuntu-server.iso
Get-Item C:\ISO\ubuntu-server.iso | Select-Object Name,Length
```

**Comprueba**: aparece `ubuntu-server.iso` con un tamaño de unos 3000000000.

**Si falla**: si tu carpeta de descargas se llama "Descargas", cambia `Downloads` por `Descargas` en la segunda línea.

### 3.3a Crear las VM con Hyper-V (solo Windows 11 Pro)

Si tu Windows es Home, salta a 3.3b.

**Paso 1: activar Hyper-V.** **Dónde: PC (PowerShell admin). Pegar: una línea a la vez.**

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
```

Si pregunta por reiniciar, escribe `Y`. Después del reinicio, abre otra vez PowerShell como administrador.

**Paso 2: conmutador conectado a tu red por cable.** Cambia `Ethernet` si en 3.1 tu adaptador tenía otro nombre.

```powershell
New-VMSwitch -Name "LAN" -NetAdapterName "Ethernet" -AllowManagementOS $true
```

**Comprueba**: aparece una tabla con `LAN` y `SwitchType External`. Es normal que la red de la PC se corte 2 o 3 segundos.

**Paso 3: crear las dos VM.** **Pegar: bloque completo.**

```powershell
foreach ($vm in "k3s-vm1","k3s-vm2") {
  New-VM -Name $vm -Generation 2 -MemoryStartupBytes 10GB -NewVHDPath "C:\VMs\$vm.vhdx" -NewVHDSizeBytes 60GB -SwitchName "LAN"
  Set-VM -Name $vm -ProcessorCount 4 -StaticMemory -CheckpointType Disabled -AutomaticStartAction Nothing -AutomaticStopAction ShutDown
  Set-VMFirmware -VMName $vm -SecureBootTemplate MicrosoftUEFICertificateAuthority
  Add-VMDvdDrive -VMName $vm -Path C:\ISO\ubuntu-server.iso
  Set-VMFirmware -VMName $vm -FirstBootDevice (Get-VMDvdDrive -VMName $vm)
}
Get-VM | Select-Object Name,State,ProcessorCount,MemoryStartup
```

**Comprueba**: la tabla final muestra `k3s-vm1` y `k3s-vm2` en estado `Off`, con 4 procesadores y 10737418240 de memoria.

**Paso 4: arrancar la primera VM y abrir su pantalla.**

```powershell
Start-VM k3s-vm1; vmconnect localhost k3s-vm1
```

Se abre una ventana con la pantalla de la VM. Sigue con 3.4. Cuando termines la VM1, repite este paso con `k3s-vm2`.

**Si falla**:

- `New-VMSwitch: ... adapter is already bound`: ya existe un conmutador externo. Mira cuál con `Get-VMSwitch` y usa su nombre en lugar de `LAN` en el paso 3.
- La VM dice "No operating system was loaded" o "Secure Boot violation": apágala (`Stop-VM k3s-vm1 -Force`) y ejecuta `Set-VMFirmware -VMName k3s-vm1 -EnableSecureBoot Off`; luego `Start-VM k3s-vm1`.

### 3.3b Crear las VM con VirtualBox (Windows 11 Home)

**Paso 1.** **Dónde: NAVEGADOR en la PC.** Descarga e instala VirtualBox 7 para Windows desde `https://www.virtualbox.org/wiki/Downloads` (botón "Windows hosts"). Acepta todo con las opciones por defecto. Si pide instalar "Python bindings" puedes decir que no.

**Paso 2: nombre de tu adaptador para el modo puente.** **Dónde: PC (PowerShell admin).**

```powershell
Set-Alias vbox "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
vbox list bridgedifs | Select-String "^Name:"
```

**Comprueba**: aparece algo como `Name: Realtek PCIe GbE Family Controller`. Copia el texto después de `Name:` (el del cable, no el del Wi-Fi).

**Paso 3: crear las dos VM.** **Pegar: bloque completo**, cambiando el texto entre comillas de `$nic` por el nombre del paso 2.

```powershell
Set-Alias vbox "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$nic = "Realtek PCIe GbE Family Controller"
foreach ($vm in "k3s-vm1","k3s-vm2") {
  vbox createvm --name $vm --ostype Ubuntu_64 --basefolder C:\VMs --register
  vbox modifyvm $vm --cpus 4 --memory 10240 --nic1 bridged --bridgeadapter1 $nic --boot1 dvd --boot2 disk --audio-enabled off
  vbox createmedium disk --filename "C:\VMs\$vm\$vm.vdi" --size 61440
  vbox storagectl $vm --name SATA --add sata --controller IntelAhci
  vbox storageattach $vm --storagectl SATA --port 0 --device 0 --type hdd --medium "C:\VMs\$vm\$vm.vdi"
  vbox storageattach $vm --storagectl SATA --port 1 --device 0 --type dvddrive --medium C:\ISO\ubuntu-server.iso
}
vbox list vms
```

**Comprueba**: `list vms` muestra `"k3s-vm1"` y `"k3s-vm2"`.

**Paso 4: arrancar la VM1 con ventana.**

```powershell
vbox startvm k3s-vm1
```

Se abre la ventana de la VM. Sigue con 3.4 y después repite con `k3s-vm2`.

**Si falla**: si VirtualBox muestra una tortuga verde abajo a la derecha, funciona en modo lento porque Hyper-V/WSL está activo. Es aceptable. Si la VM no arranca con error "VT-x/AMD-V", revisa 3.1 punto 2.

### 3.4 Instalar Ubuntu Server en cada VM

Haz esto en la ventana de la VM. Usa las flechas y Enter; Tab cambia de campo; la barra espaciadora marca casillas.

1. **GRUB**: elige "Try or Install Ubuntu Server" (Enter).
2. **Language**: `Español` (o English, da igual).
3. **Actualización del instalador**: "Continuar sin actualizar".
4. **Teclado**: `Spanish (Latin American)` (o el que uses).
5. **Tipo de instalación**: "Ubuntu Server" (no "minimized").
6. **Red**: aparece `eth0` (Hyper-V) o `enp0s3` (VirtualBox) con una IP por DHCP. Elige esa interfaz, Enter, "Editar IPv4", Método **Manual** y llena: Subred `192.168.1.0/24` (tu red); Dirección `192.168.1.201` para la VM1 y `192.168.1.202` para la VM2; Puerta de enlace: tu gateway; Servidores de nombres: tu DNS y `1.1.1.1` separados por coma; Dominios de búsqueda: vacío. Guarda y "Hecho". **Anota el nombre de la interfaz** (`eth0` o `enp0s3`).
7. **Proxy**: vacío. **Mirror**: el que sugiere.
8. **Almacenamiento**: "Usar un disco entero" y **desmarca** "Configurar este disco como un grupo LVM" (así Ubuntu usa los 60 GB completos). Confirma "Continuar".
9. **Perfil**: Tu nombre `Alexis`, Nombre del servidor `k3s-vm1` (o `k3s-vm2`), Usuario `alexis`, contraseña la que quieras (anótala).
10. **Ubuntu Pro**: "Omitir".
11. **SSH**: marca **"Instalar servidor OpenSSH"**. No importes llaves.
12. **Snaps**: no marques ninguno. "Hecho".
13. Espera a que diga "Instalación completa" y elige "Reiniciar ahora". Si pide "remove the installation medium", presiona Enter.

**Comprueba**: tras reiniciar aparece `k3s-vm1 login:`. Entra con `alexis` y tu contraseña y escribe:

```bash
ip -4 -br addr; ping -c3 1.1.1.1
```

Debe mostrar la IP fija (192.168.1.201) y el ping debe responder.

**Si falla**:

- La VM arranca de nuevo el instalador: quita el disco. Hyper-V: `Get-VMDvdDrive -VMName k3s-vm1 | Remove-VMDvdDrive` (PowerShell admin). VirtualBox: `vbox storageattach k3s-vm1 --storagectl SATA --port 1 --device 0 --medium emptydrive`.
- No hay ping a internet: revisa gateway y DNS con `cat /etc/netplan/*.yaml` y avísame.

Repite 3.3 (paso 4) y 3.4 para la VM2 con IP `.202` y nombre `k3s-vm2`.

### 3.5 Que la PC no se duerma

**Dónde: PC (PowerShell admin). Pegar: una línea a la vez.**

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
```

Cada vez que enciendas la PC para trabajar, arranca las VM: Hyper-V `Start-VM k3s-vm1,k3s-vm2`; VirtualBox `vbox startvm k3s-vm1 --type headless; vbox startvm k3s-vm2 --type headless` (sin ventana). Para trabajar con ellas siempre usarás SSH desde la laptop.

**Evidencia: no hace falta** (opcional: captura de la PowerShell después de los dos `powercfg`).

**Antes de la Parte 4**: deja las 2 VM encendidas. Desde aquí ya no usas la ventana de las VM: todo es por SSH desde la laptop. Puedes pasar directo a 4.1.

## Parte 4. Conexión entre las tres máquinas (30 min)

### 4.1 Llave SSH y sudo sin contraseña en las VM

**Dónde: LAPTOP. Pegar: una línea a la vez.** Cada `ssh-copy-id` pregunta `yes` y la contraseña de `alexis` en esa VM.

```bash
ssh-copy-id -i ~/.ssh/k3s_lab.pub "$VM_USER@$IP_VM1"
ssh-copy-id -i ~/.ssh/k3s_lab.pub "$VM_USER@$IP_VM2"
for ip in $IP_VM1 $IP_VM2; do ssh -t -i ~/.ssh/k3s_lab "$VM_USER@$ip" "echo '$VM_USER ALL=(ALL) NOPASSWD: ALL' | sudo tee /etc/sudoers.d/90-k3s-lab && sudo chmod 440 /etc/sudoers.d/90-k3s-lab"; done
```

El último comando pide la contraseña de `alexis` una vez por VM (para el primer `sudo`).

**Comprueba**: **Pegar: bloque completo.**

```bash
for ip in $IP_VM1 $IP_VM2; do ssh -i ~/.ssh/k3s_lab -o BatchMode=yes "$VM_USER@$ip" 'echo "$(hostname): ssh y sudo OK $(sudo -n true && echo si)"'; done
ssh -i ~/.ssh/k3s_lab -o BatchMode=yes "$LAPTOP_USER@$IP_LAPTOP" 'echo "$(hostname): ssh y sudo OK $(sudo -n true && echo si)"'
```

Deben salir 3 líneas que terminan en `ssh y sudo OK si`, sin pedir contraseña.

**Evidencia (recomendada).** **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
ev 04a-ssh-sudo bash -c 'for ip in $IP_VM1 $IP_VM2 $IP_LAPTOP; do u=$VM_USER; [ "$ip" = "$IP_LAPTOP" ] && u=$LAPTOP_USER; ssh -i ~/.ssh/k3s_lab -o BatchMode=yes "$u@$ip" "echo \$(hostname): ssh con llave OK, sudo sin contrasena \$(sudo -n true && echo OK)"; done'
```

### 4.2 Actualizar las VM y poner la hora

**Dónde: LAPTOP. Pegar: bloque completo.** Tarda de 3 a 10 minutos.

```bash
for ip in $IP_VM1 $IP_VM2; do
  ssh -i ~/.ssh/k3s_lab "$VM_USER@$ip" 'sudo DEBIAN_FRONTEND=noninteractive apt-get update -q && sudo DEBIAN_FRONTEND=noninteractive apt-get -y -q upgrade && sudo timedatectl set-timezone America/Cancun && sudo timedatectl set-ntp true && echo "$(hostname) listo"'
done
sudo timedatectl set-ntp true
```

**Comprueba**: termina con `k3s-vm1 listo` y `k3s-vm2 listo`.

**Evidencia: no hace falta.**

### 4.3 Hora, interfaz y latencia

**Dónde: LAPTOP. Pegar: bloque completo.**

```bash
for ip in $IP_VM1 $IP_VM2; do ssh -i ~/.ssh/k3s_lab "$VM_USER@$ip" 'echo "$(hostname) hora=$(date +%T) interfaz=$(ip -o -4 route show default | awk "{print \$5}")"'; done
echo "laptop  hora=$(date +%T) interfaz=$WIFI_IFACE"
echo "== Latencia laptop -> VM1 (20 paquetes)"; ping -c 20 -i 0.2 "$IP_VM1" | tail -2
echo "== Latencia VM1 -> laptop"; ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM1" "ping -c 20 -i 0.2 $IP_LAPTOP | tail -2"
```

**Comprueba**:

- Las tres horas coinciden (diferencia de 1 o 2 segundos como máximo).
- Anota la **interfaz** de las VM (`eth0` o `enp0s3`): va en la Parte 6.
- En latencia, `0% packet loss` y el promedio (`avg`, segundo número de `rtt min/avg/max`) menor a 20 ms. Si el máximo pasa de 200 ms seguido, acerca la laptop al router.

**Si falla**: si el ping no llega en una dirección, puede ser el firewall de la laptop: `sudo ufw allow from $LAN_CIDR`. Si nada llega entre PC y laptop, el router aísla los clientes Wi-Fi ("AP isolation" o "aislamiento de clientes"): desactívalo en el router o conecta la laptop por cable con un adaptador USB.

**Evidencia (obligatoria)**: sirve para explicar en la documentación la diferencia entre cable y Wi-Fi. **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
ev 04b-hora-latencia bash -c 'for ip in $IP_VM1 $IP_VM2; do ssh -i ~/.ssh/k3s_lab "$VM_USER@$ip" "echo \$(hostname) hora=\$(date +%T)"; done; echo "laptop hora=$(date +%T)"; echo "== laptop (Wi-Fi) -> VM1 (cable)"; ping -c 20 -i 0.2 $IP_VM1 | tail -2; echo "== VM1 -> VM2 (las dos por cable)"; ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM1" "ping -c 20 -i 0.2 $IP_VM2 | tail -2"'
```

## Parte 5. GitHub y el repositorio nuevo (1 a 1.5 h)

### 5.1 Iniciar sesión en GitHub desde la terminal

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
gh auth login
```

Responde con las flechas y Enter:

1. "Where do you use GitHub?": `GitHub.com`
2. "What is your preferred protocol for Git operations?": `HTTPS`
3. "Authenticate Git with your GitHub credentials?": `Yes`
4. "How would you like to authenticate?": `Login with a web browser`
5. Copia el código de 8 caracteres que muestra, presiona Enter, se abre Firefox (si no, entra a `https://github.com/login/device`), pega el código y autoriza.

**Comprueba**: `gh auth status` dice `Logged in to github.com account Alex1sCastillo`.

**Evidencia: no hace falta.**

### 5.2 Token para Flux

Flux necesita un token para leer y escribir en el repo desde el cluster.

**Dónde: NAVEGADOR.**

1. En GitHub, clic en tu foto (arriba a la derecha), **Settings**.
2. Al final del menú izquierdo, **Developer settings**.
3. **Personal access tokens**, **Tokens (classic)**, botón **Generate new token**, **Generate new token (classic)**.
4. Note: `flux-k3s-lab`. Expiration: `30 days`.
5. Marca la casilla **repo** (se marcan todas sus subcasillas) y **write:packages**.
6. Abajo, **Generate token**. Copia el token (empieza con `ghp_`). Solo se muestra una vez.

**Dónde: LAPTOP. Pegar: una línea a la vez.** La primera línea espera que pegues el token (no se ve al pegarlo) y Enter.

```bash
read -rsp "Pega el token y presiona Enter: " T; echo
printf 'export TF_VAR_github_token=%s\n' "$T" > ~/.config/store-lab/token.env; chmod 600 ~/.config/store-lab/token.env; unset T
source ~/.config/store-lab/token.env; echo "longitud del token: ${#TF_VAR_github_token}"
```

**Comprueba**: la longitud es 40. Nunca pegues el token en el chat ni en archivos del repo.

**Evidencia: ninguna, a propósito.** No tomes captura de la página del token ni lo pegues en ningún archivo.

### 5.3 Descargar el kit

**Dónde: NAVEGADOR en la laptop.** Abre esta conversación y descarga `kit-k8s.zip`.

**Dónde: LAPTOP.**

```bash
ls -l ~/Descargas/kit-k8s.zip ~/Downloads/kit-k8s.zip 2>/dev/null
```

**Comprueba**: aparece en una de las dos carpetas. Anota cuál; en los comandos siguientes uso `~/Descargas` (cámbialo a `~/Downloads` si es tu caso).

**Evidencia: no hace falta.**

### 5.4 Crear el repo nuevo a partir de tu rama de pruebas

El repo nuevo conserva todo el historial y los archivos de la práctica anterior (rama `pruebas-alexis`, que ya está completa en la laptop) y le agrega el kit.

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
cd ~ && git clone ~/distributedsystems-emiliano "$REPO_DIR"
cd "$REPO_DIR" && git branch --show-current
git checkout -b main
git remote remove origin
mkdir -p /tmp/kit && unzip -q -o ~/Descargas/kit-k8s.zip -d /tmp/kit && ls /tmp/kit
rsync -a /tmp/kit/kit-k8s/ "$REPO_DIR"/
cat gitignore-additions.txt >> .gitignore && rm gitignore-additions.txt
git status --short | wc -l
```

**Comprueba**:

- La segunda línea imprime `pruebas-alexis`.
- `ls /tmp/kit` muestra `kit-k8s`.
- La última línea muestra un número grande (más de 150 archivos nuevos o cambiados).

**Si falla**: si `git clone` dice que la carpeta ya existe, bórrala con `rm -rf "$REPO_DIR"` (solo si no habías trabajado en ella) y repite.

**Evidencia: no hace falta** (el historial del repo ya lo demuestra).

### 5.5 Poner tus datos en los archivos

**Dónde: LAPTOP (dentro de `$REPO_DIR`). Pegar: bloque completo.**

```bash
cd "$REPO_DIR"
if [ "$GH_USER" != "Alex1sCastillo" ] || [ "$GH_REPO" != "distributedsystems-k8s" ]; then
  grep -rl --exclude-dir=.git -e alex1scastillo -e Alex1sCastillo -e distributedsystems-k8s . \
    | xargs sed -i -e "s/alex1scastillo/${GH_USER,,}/g" -e "s/Alex1sCastillo/$GH_USER/g" -e "s/distributedsystems-k8s/$GH_REPO/g"
fi
sed -i "s/192.168.1.240-192.168.1.242/$METALLB_RANGE/" deploy/platform/configs/metallb-pool.yaml
sed -i "s/192.168.1.240/$IP_VIP/g" deploy/platform/configs/traefik-config.yaml monitoring/nagios-external/docker-compose.yml monitoring/nagios-external/external.cfg
sed -i -e "s/192.168.1.201/$IP_VM1/" -e "s/192.168.1.202/$IP_VM2/" -e "s/192.168.1.11\$/$IP_LAPTOP/" monitoring/nagios-external/external.cfg
echo "== Pool de MetalLB";   grep -A1 "addresses:" deploy/platform/configs/metallb-pool.yaml
echo "== IP de Traefik";      grep loadBalancerIPs deploy/platform/configs/traefik-config.yaml
echo "== Imagenes";           grep "name: ghcr.io" deploy/overlays/dev/kustomization.yaml
```

**Comprueba**: el pool y la IP de Traefik son los tuyos; las imágenes dicen `ghcr.io/<tu usuario en minúsculas>/store-...`.

**Evidencia (recomendada).** **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
ev 05a-datos-repo bash -c 'cd "$REPO_DIR"; grep -A1 "addresses:" deploy/platform/configs/metallb-pool.yaml; grep loadBalancerIPs deploy/platform/configs/traefik-config.yaml; grep "name: ghcr.io" deploy/overlays/dev/kustomization.yaml'
```

### 5.6 Descargar el operador de RabbitMQ

**Dónde: LAPTOP.**

```bash
bash scripts/fetch-vendor.sh
```

**Comprueba**: termina con `>> OK: deploy/platform/controllers/rabbitmq-operator/cluster-operator.yml (NNNN lineas)`.

**Si falla**: el mensaje trae el comando para usar la última versión publicada; cópialo y ejecútalo.

**Evidencia: no hace falta.**

### 5.7 Generar y cifrar los secretos

El script crea contraseñas aleatorias para todo (MariaDB, MongoDB, Redis, RabbitMQ, Grafana, la API de administración) y las cifra con tu llave `age`. En Git solo quedan cifradas.

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
source ~/.config/store-lab/token.env
GITHUB_TOKEN="$TF_VAR_github_token" bash scripts/generate-secrets.sh
grep -L '^sops:' $(find deploy -name '*.sops.yaml')
```

**Comprueba**:

- El script imprime `cifrado:` para 8 archivos.
- La última línea **no imprime nada** (todos están cifrados).

**Muy importante**: haz una copia de `~/.config/sops/age/keys.txt` (USB o gestor de contraseñas). Sin esa llave nadie puede descifrar los secretos y habría que generarlos de nuevo. Las contraseñas en claro quedan en `~/.config/store-lab/passwords.env` (solo en tu laptop).

**Si falla**: `Falta el comando sops`: repite la Parte 2.1. Si un archivo aparece en la última línea, ejecuta `FORCE=1 GITHUB_TOKEN="$TF_VAR_github_token" bash scripts/generate-secrets.sh`.

**Evidencia (obligatoria)**: demuestra que en Git los secretos van cifrados. Nunca guardes `passwords.env`. **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
ev 05b-secretos-cifrados bash -c 'cd "$REPO_DIR"; head -14 deploy/platform/data/mariadb/secrets.sops.yaml; echo "== archivos sin cifrar (debe quedar vacio):"; grep -L "^sops:" $(find deploy -name "*.sops.yaml")'
```

### 5.8 Primer commit y crear el repo en GitHub

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
git add -A
git diff --cached --name-only | grep '^deploy/.*\.sops\.yaml$' | xargs grep -L '^sops:'
git diff --cached --name-only | grep -E 'tfstate|tfvars$|keys.txt|passwords.env' 
git commit -m "Migracion a Kubernetes: plataforma, GitOps, CI/CD, observabilidad y seguridad"
gh repo create "$GH_USER/$GH_REPO" --public --source=. --remote=origin --push
```

**Comprueba**:

- Las líneas 2 y 3 **no imprimen nada** (no se suben secretos en claro ni archivos locales).
- La última termina con algo como `branch 'main' set up to track 'origin/main'`. En el navegador, `https://github.com/<tu usuario>/distributedsystems-k8s` muestra los archivos.

**Si falla**: si la línea 2 o 3 imprimen un archivo, **no hagas commit**: dímelo.

**Si `gh repo create` dice `Name already exists on this account`**: el repo ya existe en GitHub (lo creaste a mano). Conéctalo y sube, **una línea a la vez**: `git remote add origin "https://github.com/$GH_USER/$GH_REPO.git"` y `git push -u origin main`. Si el push dice `rejected` porque el repo de GitHub ya tiene un README, primero `git pull --no-rebase --allow-unrelated-histories origin main`, guarda el mensaje que abre (Ctrl+O, Enter, Ctrl+X) y repite el push.

**Evidencia (obligatoria)**: captura de la página del repo en GitHub con la lista de carpetas → `05c-repo-github.png`.

### 5.9 Invitar a Emiliano

**Dónde: LAPTOP.**

```bash
gh api -X PUT "repos/$GH_USER/$GH_REPO/collaborators/EmilianoBurgos10" -f permission=push
```

Emiliano recibe un correo y debe aceptar la invitación.

**Evidencia (opcional)**: cuando Emiliano acepte, captura de Settings, Collaborators.

### 5.10 Ver los primeros workflows

El push dispara dos workflows: `ci` (pruebas, imágenes, escaneo, validaciones) y `release` (publica y firma las imágenes).

**Dónde: LAPTOP.**

```bash
gh run list --limit 5
gh run watch
```

`gh run watch` pregunta cuál seguir; elige `release`. Tarda de 5 a 10 minutos. También lo ves en el navegador: pestaña **Actions** del repo.

**Comprueba**: `gh run list` muestra `release` y `ci` con `completed success` (palomita verde).

**Si falla**: abre el workflow rojo en el navegador, clic en el job rojo y copia las últimas líneas del paso que falló. Casos conocidos:

- `nginx:1.30.8-alpine-otel: not found` o `node:22.23.5-alpine3.24: not found`: en el Dockerfile que falló cambia esa línea `FROM` por `FROM nginx:stable-alpine-otel` (o por `FROM node:22-alpine`), y luego `git commit -am "imagen base estable" && git pull --rebase && git push`.
- Falla el paso **Prueba de arranque**: copia las líneas de `docker logs` que salen arriba del error y mándamelas.
- Trivy marca vulnerabilidades **CRITICAL**: el reporte dice el paquete. Suele arreglarse solo al reconstruir días después; mientras, avísame y lo resolvemos.
- `manifests` falla: copia el error (normalmente un nombre de archivo).

**Evidencia (obligatoria)**: captura de la pestaña **Actions** con `ci` y `release` en verde → `05d-actions.png`. **Recomendada**: abre el run de `ci` y captura la lista de jobs (app-tests, web-build, images, iac, manifests) → `05d-ci-jobs.png`.

### 5.11 Hacer públicas las imágenes

El cluster descarga las imágenes de GHCR sin contraseña, así que deben ser públicas.

**Dónde: NAVEGADOR.** Entra a `https://github.com/<tu usuario>?tab=packages`. Para **cada uno** de `store-api`, `store-web` y `store-worker`:

1. Clic en el paquete.
2. A la derecha, **Package settings**.
3. Abajo, en "Danger Zone", **Change visibility**, **Public**, escribe el nombre del paquete y confirma.

**Comprueba**: **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
for i in store-api store-web store-worker; do
  tok=$(curl -s "https://ghcr.io/token?scope=repository:${GH_USER,,}/$i:pull" | jq -r .token)
  printf '%-13s ' "$i"; curl -s -H "Authorization: Bearer $tok" "https://ghcr.io/v2/${GH_USER,,}/$i/tags/list" | jq -c '.tags'
done
```

Cada línea muestra etiquetas como `["main","main-1a2b3c4-20261125...","sha-1a2b3c4"]`. Si dice `null` o error `UNAUTHORIZED`, ese paquete sigue privado.

**Evidencia (obligatoria).** **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
ev 05e-imagenes-ghcr bash -c 'for i in store-api store-web store-worker; do tok=$(curl -s "https://ghcr.io/token?scope=repository:${GH_USER,,}/$i:pull" | jq -r .token); printf "%-13s " "$i"; curl -s -H "Authorization: Bearer $tok" "https://ghcr.io/v2/${GH_USER,,}/$i/tags/list" | jq -c .tags; done'
```

**Recomendada**: captura de la página Packages con los 3 paquetes en público → `05f-paquetes.png`.

## Parte 6. Crear el cluster con OpenTofu (fase 1, 30 a 45 min)

### 6.1 Versión de K3s y archivo de variables

**Dónde: LAPTOP. Pegar: bloque completo**, pero antes cambia `VM_IFACE` por la interfaz de las VM que anotaste en 4.3 (`eth0` o `enp0s3`).

```bash
VM_IFACE=eth0
cd "$REPO_DIR/infra/terraform/envs/dev"
K3S=$(curl -s https://update.k3s.io/v1-release/channels | jq -r '.data[] | select(.id=="stable") | .latest')
echo "K3s estable: $K3S"
cat > terraform.tfvars <<TFVARS
environment   = "dev"
k3s_version   = "$K3S"
lan_cidr      = "$LAN_CIDR"
metallb_range = "$METALLB_RANGE"
github_owner  = "$GH_USER"
github_repo   = "$GH_REPO"
nodes = [
  { name = "k3s-vm1", host = "$IP_VM1", user = "$VM_USER", iface = "$VM_IFACE", link = "wired" },
  { name = "k3s-vm2", host = "$IP_VM2", user = "$VM_USER", iface = "$VM_IFACE", link = "wired" },
  { name = "k3s-laptop", host = "$IP_LAPTOP", user = "$LAPTOP_USER", iface = "$WIFI_IFACE", link = "wifi" },
]
TFVARS
cat terraform.tfvars
```

**Comprueba**: `K3s estable:` muestra algo como `v1.37.2+k3s1` (no vacío) y el archivo tiene tus IPs.

**Si falla**: si la versión sale vacía, usa la del ejemplo: `sed -i 's/k3s_version   = ""/k3s_version   = "v1.37.2+k3s1"/' terraform.tfvars`.

**Evidencia (opcional)**: `ev 06-tfvars cat "$REPO_DIR/infra/terraform/envs/dev/terraform.tfvars"` (no tiene secretos, solo IPs y nombres).

### 6.2 Inicializar OpenTofu

**Dónde: LAPTOP (en `infra/terraform/envs/dev`). Pegar: una línea a la vez.**

```bash
tofu init
tofu validate
```

**Comprueba**: `OpenTofu has been successfully initialized!` y `Success! The configuration is valid.`

**Si falla**: `Failed to query available provider packages`: sin internet o registro caído; reintenta en unos minutos.

**Evidencia: no hace falta.**

### 6.3 Crear el cluster (paso 1 de 2)

Este paso entra por SSH a los 3 nodos, abre los puertos, instala K3s en orden (vm1, vm2, laptop) y copia el kubeconfig a la laptop.

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
source ~/.config/store-lab/token.env
tofu apply -target=module.network -target=module.k3s_nodes
```

Muestra lo que va a crear y pregunta `Enter a value:`. Escribe `yes` y Enter. Verás mensajes `Still creating...` por varios minutos; es normal (descarga e instala K3s en cada nodo). Al final aparece un aviso amarillo sobre `-target`: también es normal.

**Comprueba**: termina con `Apply complete! Resources: 6 added` (o un número parecido). Luego:

```bash
kubectl get nodes -o wide -L lab.store/link
```

Deben salir los 3 nodos en `Ready`, con ROLES `control-plane,etcd` y la columna LINK `wired`, `wired`, `wifi`.

**Si falla** (copia el error):

| Error | Causa y solución |
| --- | --- |
| `ssh: handshake failed` / `unable to authenticate` | La llave no está en ese nodo: repite 4.1 o 2.3 para esa IP. |
| Se queda en `Still creating...` más de 15 min en un nodo | `sudo` pide contraseña: repite el sudoers de 2.2 o 4.1. Cancela con Ctrl+C y vuelve a correr el `tofu apply`. |
| `!! k3s-xxx no quedo Ready` | Entra al nodo y mira `sudo journalctl -u k3s -n 80 --no-pager`. Si dice `failed to find interface`, la `iface` en `terraform.tfvars` está mal. |
| `too many learner members in cluster` | etcd aún agrega el nodo anterior: espera 1 minuto y vuelve a correr el mismo `tofu apply`. |
| `x509: certificate has expired or is not yet valid` | Hora distinta entre nodos: repite 4.2 y 4.3. |
| `curl: (6) Could not resolve host: get.k3s.io` | El nodo no tiene DNS: revisa en esa VM `resolvectl status`. |

**Evidencia (obligatoria)**:

1. Captura de la terminal con el final del `tofu apply` (`Apply complete!`) → `06a-tofu-apply.png`.
2. **Dónde: LAPTOP:** `ev 06b-nodos kubectl get nodes -o wide -L lab.store/link`. Es la evidencia central del cluster: 3 nodos, 2 por cable y 1 por Wi-Fi.

**Recomendada**: video corto (los últimos 30 s del apply y el `kubectl get nodes`).

### 6.4 Almacenamiento y Flux (paso 2 de 2)

**Dónde: LAPTOP (en `infra/terraform/envs/dev`). Pegar: una línea a la vez.**

```bash
tofu apply
```

Escribe `yes`. Crea la clase de almacenamiento `local-path-retain`, el secreto de SOPS y arranca Flux, que hace un commit en tu repo con la carpeta `clusters/dev/flux-system`.

**Comprueba**:

```bash
kubectl get storageclass
flux check
cd "$REPO_DIR" && git pull
ls clusters/dev
```

- `storageclass` muestra `local-path (default)` y `local-path-retain`.
- `flux check` termina con `✔ all checks passed`.
- `git pull` trae el commit de Flux; `ls clusters/dev` muestra `apps.yaml  flux-system  optional.yaml  platform.yaml`.

**Si falla**:

- `Error: kubernetes ... connection refused`: el kubeconfig no se generó; revisa que exista `ls -l ~/.kube/k3s-lab.yaml` y que `kubectl get nodes` funcione.
- `401 Bad credentials` o `authentication required`: el token no se cargó; `source ~/.config/store-lab/token.env` y repite.

**Regla desde ahora**: Flux también hace commits en tu repo (actualizaciones de imágenes). Antes de cada `git push` tuyo, ejecuta `git pull --rebase`.

**Evidencia (recomendada)**: `ev 06c-flux-check bash -c 'kubectl get storageclass; flux check'` y, en GitHub, captura del commit que hizo Flux al instalarse (pestaña Commits; el que agrega `clusters/dev/flux-system`) → `06d-commit-flux.png`.

### 6.5 Estado remoto con bloqueo (5 min)

El plan pide que el estado de Terraform esté en un lugar compartido y con candado. Hasta ahora está en un archivo de la laptop (`terraform.tfstate`). Este paso lo mueve al propio cluster: queda como un Secret (cifrado en etcd) y OpenTofu toma un candado (un Lease de Kubernetes) mientras trabaja, así la laptop y el runner de CI (9.5) no se pisan. No se pudo hacer desde el principio porque el cluster todavía no existía.

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
cd "$REPO_DIR/infra/terraform/envs/dev"
cp backend.tf backend-local.tf.example
cp backend-kubernetes.tf.example backend.tf
tofu init -migrate-state -force-copy
tofu plan
kubectl -n kube-system get secret tfstate-default-store-dev
mv terraform.tfstate ~/.config/store-lab/terraform.tfstate.respaldo-local
```

**Comprueba**:

- `tofu init` dice `Successfully configured the backend "kubernetes"!`.
- `tofu plan` termina con `No changes.` (el estado se copió completo).
- `kubectl` muestra el Secret `tfstate-default-store-dev`.

Después sube el cambio. **Pegar: una línea a la vez.**

```bash
cd "$REPO_DIR" && git add infra/terraform/envs/dev && git status --short
git commit -m "OpenTofu: estado remoto con bloqueo en el cluster" && git pull --rebase && git push
```

En `git status` deben salir `backend.tf` y `backend-local.tf.example`, y **no** debe salir ningún `terraform.tfstate` ni `terraform.tfvars` (están ignorados). También puede salir .terraform.lock.hcl: es normal y sí se sube. Si sale un tfstate o un tfvars, no hagas commit y avísame.

**Si falla**:

- `Failed to get existing workspaces ... connection refused`: la VM1 está apagada o falta `~/.kube/k3s-lab.yaml`. Revisa `kubectl get nodes` y repite `tofu init -migrate-state -force-copy`.
- `tofu plan` muestra cambios: no apliques nada; copia la salida y mándamela.
- Para volver al estado local: `cp backend-local.tf.example backend.tf && tofu init -migrate-state -force-copy`.

**Evidencia (obligatoria)**: `ev 06e-estado-remoto bash -c 'kubectl -n kube-system get secret tfstate-default-store-dev; grep -B2 -A5 "backend" "$REPO_DIR/infra/terraform/envs/dev/backend.tf"'`. **Opcional**: mientras corre un `tofu plan` en otra terminal, `kubectl -n kube-system get lease | grep tfstate` muestra el candado.

## Parte 7. Flux instala la plataforma (fases 5 y 2, 20 a 40 min de espera)

Flux lee `clusters/dev/` y aplica todo en este orden (cada paso espera al anterior):

| Kustomization | Qué instala | Tiempo típico |
| --- | --- | --- |
| platform-controllers-base | namespaces, repositorios de charts, cert-manager, MetalLB | 3 a 5 min |
| platform-controllers | operadores de MariaDB, MongoDB, Redis y RabbitMQ | 3 a 6 min |
| platform-configs | autoridad certificadora, IP virtual (MetalLB), ajustes de Traefik | 1 min |
| platform-data | Galera x3 + ProxySQL x2, MongoDB x3, Redis + Sentinel | 5 a 12 min |
| platform-queues | RabbitMQ x3 y su Job de usuarios/colas | 3 a 6 min |
| platform-observability | Grafana LGTM, colectores de OpenTelemetry | 3 a 5 min |
| apps | tienda: web x3, API x3, worker x2, migración (Job), Ingress | 2 a 4 min |
| observability-configs, image-automation | dashboards, alertas, actualización automática de imágenes | 1 min |

### 7.1 Seguir el avance

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
flux get kustomizations --watch
```

Se actualiza solo. Espera a que **todas** muestren `True` en READY (Ctrl+C para salir). En otra terminal (con `bash`) puedes ver los pods:

```bash
watch -n 5 'kubectl get pods -A | grep -v -E "Running|Completed"'
```

Al final esa lista queda vacía (solo el encabezado).

**Evidencia (obligatoria)**: cuando todo esté en True. **Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
ev 07a-kustomizations flux get kustomizations
ev 07b-helmreleases flux get helmreleases -A
ev 07c-pods-por-nodo kubectl get pods -A -o wide
```

**Opcional**: video de 1 min de `flux get kustomizations --watch` mientras pasan a True (muestra a Flux instalando todo desde Git).

### 7.2 Cómo revisar cuando algo se queda en False

**Pegar: una línea a la vez** (cambia el nombre por el que esté en False, y `<namespace>`/`<pod>` por los que veas en la lista de pods).

```bash
flux get kustomizations
kubectl -n flux-system describe kustomization platform-data | tail -20
flux get helmreleases -A
kubectl get pods -A | grep -v -E "Running|Completed"
kubectl -n <namespace> describe pod <pod> | tail -25
kubectl -n <namespace> logs <pod> --all-containers --tail=50
flux reconcile kustomization platform-data --with-source
```

| Mensaje | Causa y solución |
| --- | --- |
| `dependency 'flux-system/xxx' is not ready` | Normal: espera a que la anterior termine. |
| HelmRelease `no 'x.y.x' chart with version matching` | Esa versión del chart ya no existe. Mira las disponibles (ej. `helm repo add jetstack https://charts.jetstack.io` y luego `helm search repo jetstack/cert-manager --versions`; las primeras líneas son las más nuevas), cambia la línea `version:` del archivo en `deploy/platform/...`, commit, `git pull --rebase`, push. |
| `decryption failed` / `sops` | Falta el secreto `sops-age`: `kubectl -n flux-system get secret sops-age`. Si no existe, repite `tofu apply` (6.4). |
| Pod `ImagePullBackOff` en `store` | Las imágenes de GHCR siguen privadas (5.11). Al hacerlas públicas, `kubectl -n store delete pod --all`. |
| Pod `Pending` con `didn't match pod anti-affinity` | Un nodo no está Ready (`kubectl get nodes`). |
| MariaDB sin Ready mucho tiempo | `kubectl -n mariadb get mariadb store-galera -o jsonpath='{.status.conditions}'` y avísame con esa salida. |
| `rabbitmq-bootstrap` con error | `kubectl -n messaging logs job/rabbitmq-bootstrap`; un 401 indica que el operador aún no crea el usuario: espera. |
| `catalog-init` con `Access denied` | Los permisos (Grant) aún no se aplican: espera 1 a 2 minutos; el Job reintenta solo. |
| Timeouts entre servicios (NetworkPolicy) | Prueba quitar las políticas del namespace: `kubectl -n <ns> delete networkpolicy --all`. Si así funciona, dime el namespace (Flux las vuelve a crear en 10 min). |

**Evidencia (recomendada)**: si algo falló y lo arreglaste, guarda el error con `ev 07-problema-1 <el comando que lo muestra>` y anótalo (síntoma, causa y solución). Va en la tabla "Problemas encontrados" de `docs/IMPLEMENTACION_K8S.md`; los problemas reales resueltos valen mucho en la documentación.

## Parte 8. Entrar a la tienda y verificación base (30 min)

### 8.1 Nombres tienda.lab y grafana.lab

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
echo "$IP_VIP tienda.lab grafana.lab migracion.lab" | sudo tee -a /etc/hosts
kubectl -n kube-system get svc traefik
```

**Comprueba**: el Service `traefik` tiene en EXTERNAL-IP tu `IP_VIP`.

**Dónde: PC.** Abre el Bloc de notas **como administrador** (Inicio, escribe "Bloc de notas", clic derecho, "Ejecutar como administrador"), Archivo, Abrir, `C:\Windows\System32\drivers\etc\hosts` (elige "Todos los archivos"), agrega al final la línea `192.168.1.240 tienda.lab grafana.lab migracion.lab` (con tu IP virtual) y guarda.

**Si falla**: si EXTERNAL-IP dice `<pending>`, revisa `kubectl -n metallb-system get ipaddresspool,l2advertisement` y que los nodos tengan la etiqueta `lab.store/link=wired` (`kubectl get nodes -L lab.store/link`).

**Evidencia (recomendada)**: `ev 08a-traefik-vip kubectl -n kube-system get svc traefik`.

### 8.2 Abrir la tienda

**Dónde: NAVEGADOR.** Abre `http://tienda.lab`. Debe verse "Tienda distribuida" con productos, reseñas y la tabla de trazas. Luego `https://tienda.lab`: Firefox avisa que el certificado no es de confianza (lo firmó tu propia autoridad del laboratorio). Clic en "Avanzado", "Aceptar el riesgo y continuar".

Opcional, para que no avise: **Dónde: LAPTOP.**

```bash
kubectl -n cert-manager get secret lab-root-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > ~/lab-ca.crt
```

Y en Firefox: Ajustes, Privacidad y seguridad, Certificados, Ver certificados, Autoridades, Importar, elige `~/lab-ca.crt`, marca "Confiar en esta CA para identificar sitios web".

**Evidencia (obligatoria)**: captura de `http://tienda.lab` → `08b-tienda-http.png`, y de `https://tienda.lab` con el panel del candado abierto, donde se vea el emisor "Store Lab CA" → `08c-tienda-https.png`. **Recomendada**: la misma captura desde la PC (demuestra que otra máquina de la red entra por la IP virtual).

### 8.3 Verificación automática (equivalente a checks.sh)

**Dónde: LAPTOP.**

```bash
cd "$REPO_DIR" && bash perf/checks-k8s.sh
```

**Comprueba**: termina con `RESULTADO: N correctas, 0 con falla` (unas 22). La salida se guarda en `perf/results/checks-<fecha>.txt`. Captura de pantalla para el reporte.

**Si falla**: cada `[FALLA]` dice qué parte. Mándame la salida completa.

**Evidencia (obligatoria)**: el script ya guardó su salida; cópiala con el nombre de la evidencia:

```bash
cp "$(ls -t "$REPO_DIR"/perf/results/checks-*.txt | head -1)" ~/evidencias-k8s/08d-checks.txt
```

### 8.4 Evidencia de esta parte

Toma capturas de: `kubectl get nodes -o wide -L lab.store/link`, `flux get kustomizations`, `kubectl get pods -A -o wide` (se ve el reparto por nodo), la tienda en el navegador y la salida de `checks-k8s.sh`.

Si fuiste haciendo las líneas **Evidencia** de 6.3, 7.1 y 8.1 a 8.3, todo esto ya está en `~/evidencias-k8s/`.

## Parte 9. CI/CD y GitOps en acción (fases 4 y 5, 1 h)

Aquí demuestras el ciclo completo: un cambio de código llega solo al cluster.

### 9.1 Cambio por Pull Request

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
cd "$REPO_DIR" && git pull --rebase
git checkout -b demo-cambio
sed -i 's/service: "store-catalog-api",/service: "store-catalog-api",\n          version: "2.1.0",/' application/src/server.js
grep -n 'version: "2.1.0"' application/src/server.js
git commit -am "api: expone la version en GET /"
git push -u origin demo-cambio
gh pr create --fill
gh pr checks --watch
```

**Comprueba**: el `grep` muestra una línea con `version: "2.1.0"`; `gh pr checks --watch` termina con todos los checks en `pass` (app-tests, web-build, images, iac, manifests). Captura de la página del Pull Request con las palomitas.

Después, **una línea a la vez**:

```bash
gh pr merge --squash --delete-branch
git checkout main && git pull --rebase
gh run watch
```

Elige el run `release`. Al terminar, Flux detecta la imagen nueva en 5 a 10 minutos. Espera ese tiempo y luego, **una línea a la vez**:

```bash
flux get images policy
git pull --rebase && git log --oneline -3
kubectl -n store rollout status deploy/store-api
curl -s http://tienda.lab/api/ | jq
```

**Comprueba**: aparece un commit de `fluxcdbot` "deploy(dev): actualiza imagenes"; `rollout status` dice `successfully rolled out` y el JSON incluye `"version": "2.1.0"`. Capturas: el commit de fluxcdbot en GitHub y la respuesta con la versión.

**Si falla**: si después de 15 minutos no hay commit de fluxcdbot, revisa `flux get images all` y `kubectl -n flux-system logs deploy/image-automation-controller --tail=30`.

**Evidencia (obligatoria)**:

1. Captura de la página del Pull Request con todos los checks en verde → `09a-pr-checks.png`.
2. Captura del commit de `fluxcdbot` en GitHub (pestaña Commits) → `09b-commit-fluxcdbot.png`.
3. **Dónde: LAPTOP:** `ev 09c-version-nueva bash -c 'curl -s http://tienda.lab/api/ | jq; kubectl -n store get deploy store-api -o jsonpath="{.spec.template.spec.containers[0].image}"; echo'`.

**Video (recomendado)** `09-ciclo-gitops.mp4`: el ciclo completo de CI/CD y GitOps. Como hay que esperar entre pasos, graba dos videos cortos: uno del `gh pr merge` y el run de `release` empezando, y otro cuando ya hay commit de fluxcdbot, con el `rollout status` y el `curl` mostrando `"version": "2.1.0"`.

### 9.2 Corrección de cambios manuales (drift)

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
kubectl -n store scale deploy/store-web --replicas=1
kubectl -n store get deploy store-web
flux reconcile kustomization apps --with-source
kubectl -n store get deploy store-web
```

**Comprueba**: después del `reconcile`, `store-web` vuelve a 3 réplicas: Git manda. (Sin el `reconcile`, Flux lo corrige solo en máximo 10 minutos.)

**Evidencia (recomendada)**: el mismo bloque, guardado. **Pegar: bloque completo.**

```bash
ev 09d-drift bash -c 'kubectl -n store scale deploy/store-web --replicas=1; kubectl -n store get deploy store-web; flux reconcile kustomization apps --with-source; kubectl -n store get deploy store-web'
```

**Opcional**: video de 30 s.

### 9.3 Rollback con git revert

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
flux suspend image update store-dev
git log --oneline -5 -- deploy/overlays/dev
git revert --no-edit $(git log --format=%h -1 -- deploy/overlays/dev)
git push
flux reconcile kustomization apps --with-source
curl -s http://tienda.lab/api/ | jq .version
flux resume image update store-dev
```

**Comprueba**: tras el revert, `version` sale `null` (versión anterior); al reanudar, Flux vuelve a la última imagen en unos minutos. Esto es el runbook `docs/runbooks/rollback.md`.

**Evidencia (recomendada)**: justo después del `curl` y antes del `flux resume`: `ev 09e-rollback bash -c 'git -C "$REPO_DIR" log --oneline -3; curl -s http://tienda.lab/api/ | jq .version'`.

### 9.4 Notificaciones de Flux en GitHub

**Dónde: NAVEGADOR.** En la pestaña Code del repo, junto al último commit aparece un círculo verde o una palomita. Al pasar el mouse se ven checks llamados `kustomization/...` publicados por Flux. Captura.

**Evidencia (recomendada)**: la captura con el mouse sobre la palomita, donde se vean los checks `kustomization/...` → `09f-estado-flux-github.png`.

### 9.5 OpenTofu en CI

El job `iac` del workflow `ci` ya corre `tofu fmt`, `tofu validate`, `tflint` y `checkov` en cada Pull Request (lo viste en 9.1). El `plan` comentado en los PR y el `apply` con aprobación necesitan un runner dentro de tu red (los nodos no son accesibles desde internet). Es opcional; si te sobra tiempo:

1. **Dónde: NAVEGADOR.** Repo, Settings, Actions, Runners, **New self-hosted runner**, Linux x64. Sigue los comandos que muestra en una carpeta `~/actions-runner` de la laptop. Cuando pregunte etiquetas, escribe `k3s-lab`.
2. **Dónde: LAPTOP. Pegar: una línea a la vez.** (Copia el tfvars fuera del repo para que el runner lo use; no se sube a Git. Si hiciste 6.5, el estado ya está en el cluster y la segunda línea no hace falta: el archivo ya no existe.)

```bash
cp "$REPO_DIR/infra/terraform/envs/dev/terraform.tfvars" ~/.config/store-lab/terraform.tfvars
cp "$REPO_DIR/infra/terraform/envs/dev/terraform.tfstate" ~/.config/store-lab/terraform.tfstate
gh variable set SELF_HOSTED_RUNNER --body true
gh secret set FLUX_GITHUB_TOKEN --body "$TF_VAR_github_token"
```

3. **Dónde: NAVEGADOR.** Settings, Environments, New environment `production`, marca **Required reviewers** y agrégate.
4. Cualquier PR que cambie `infra/terraform/` recibe un comentario con el `tofu plan`. El `apply` se lanza en Actions, workflow `terraform`, **Run workflow**, y espera tu aprobación.

**Evidencia (opcional)**: captura del comentario con el `tofu plan` en el PR → `09g-tofu-plan-pr.png`.

## Parte 10. Observabilidad (fase 6, 1 h)

### 10.1 Grafana

**Dónde: LAPTOP.** Contraseña de Grafana:

```bash
grep GRAFANA_ADMIN_PASSWORD ~/.config/store-lab/passwords.env
```

**Dónde: NAVEGADOR.** `https://grafana.lab`, usuario `admin` y esa contraseña.

1. Menú, **Dashboards**, carpeta **Tienda**: "Tienda - Servicios (RED)", "Tienda - Datos y colas" y "Tienda - Nodos y pods". Genera tráfico abriendo la tienda varias veces para que se llenen.
2. **Trazas**: menú, **Explore**, origen **Tempo**, pestaña "Search", Service Name `store-api`, Run query. Abre una traza: se ve `store-browser` (navegador), `store-web` (Nginx), `store-api` y las llamadas a MySQL, Redis, MongoDB o AMQP con sus tiempos. Captura de una traza completa.
3. También puedes copiar el *trace id* de la tabla de la tienda y pegarlo en Explore, Tempo, "TraceQL".
4. **Logs**: Explore, origen **Loki**, consulta `{service_name="store-api"}`.

**Si un panel sale vacío**: abre Explore, origen Prometheus, escribe el nombre de la métrica del panel (por ejemplo `http_server_request_duration`) y mira cómo se llama en tu versión; dime el nombre y ajusto el dashboard.

**Evidencia (obligatoria)**: el dashboard RED con tráfico → `10a-dashboard-red.png` y una traza abierta con todos sus tramos → `10c-traza.png`. **Recomendada**: `10b-dashboard-datos.png` y la consulta de Loki → `10d-logs.png`. En la laptop usa `grim -g "$(slurp)" ~/evidencias-k8s/10a-dashboard-red.png`; en la PC, Windows + Shift + S.

Según el repo de tu compañero, el profe marcó la observabilidad como opcional por el consumo de RAM. Aquí sí cabe y la necesitas para las alertas y el MTTD; si te falta tiempo el domingo, es lo primero que puedes resumir.

### 10.2 Alertas y SLO

Las alertas se cargan al arrancar Grafana. Después de que la Kustomization `observability-configs` esté en True:

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
kubectl -n observability rollout restart deploy/lgtm
kubectl -n observability rollout status deploy/lgtm
```

**Dónde: NAVEGADOR.** Grafana, Alerting, Alert rules, carpeta Tienda: p95 > 200 ms (SLO), errores > 1 %, Galera < 3 nodos, cola con atraso, mensajes en DLQ, cola sin consumidores y consumo rápido del presupuesto de errores (SLO 99.9 %). En la Parte 11 provocarás varias.

**Evidencia (recomendada)**: captura de la lista de reglas de alerta → `10e-alertas.png`. Las alertas disparadas se capturan en la Parte 11 (`11c`, `11e`).

### 10.3 Nagios externo (en la PC o en la Mac de Emiliano)

Nagios queda fuera del cluster y revisa lo que ve un usuario. **Dónde: PC.** Abre Docker Desktop y espera a que diga "Engine running". Luego en PowerShell (no hace falta admin), **una línea a la vez** (cambia la contraseña por una tuya):

```powershell
cd $env:USERPROFILE
git clone https://github.com/Alex1sCastillo/distributedsystems-k8s.git
cd distributedsystems-k8s\monitoring\nagios-external
$env:NAGIOSADMIN_PASS = "una-contrasena-tuya"
docker compose up -d
```

**Dónde: NAVEGADOR (PC).** `http://localhost:8088`, usuario `nagiosadmin` y la contraseña que pusiste. En unos minutos aparecen los checks de la tienda por HTTP, HTTPS y vencimiento del certificado, salud, Grafana y la API de Kubernetes (6443) de los 3 nodos.

**Comprueba (MTTD)**: apaga la VM2 (`Stop-VM k3s-vm2` o `vbox controlvm k3s-vm2 acpipowerbutton`), anota la hora y mira cuánto tarda Nagios en marcar `k3s-vm2` y su check 6443 en CRITICAL (está configurado cada 1 minuto). Enciéndela otra vez y mide cuánto tarda en volver a OK. Compáralo con los 8 min 54 s de la práctica anterior.

Si lo corre Emiliano en su Mac: lo mismo en la Terminal de macOS, con `export NAGIOSADMIN_PASS="..."` en lugar de la línea `$env:`, y agregando la línea de `tienda.lab` a `/etc/hosts` de la Mac (`sudo nano /etc/hosts`).

**Evidencia (obligatoria)**: Nagios con todo en OK → `10f-nagios-ok.png`; Nagios con `k3s-vm2` en CRITICAL → `10g-nagios-critical.png`; y las horas anotadas. **Dónde: LAPTOP:** `nano ~/evidencias-k8s/10h-mttd.txt`, escribe tres líneas (hora en que apagaste la VM2, hora en que Nagios marcó CRITICAL, hora en que volvió a OK) y guarda con Ctrl+O, Enter, Ctrl+X. **Recomendada**: video de la pantalla de Nagios mientras pasa a CRITICAL.

## Parte 11. Colas (fase 3, 45 min)

### 11.1 Reseñas asíncronas, idempotencia y velocidad

**Dónde: LAPTOP.**

```bash
cd "$REPO_DIR" && bash perf/reviews-async.sh 100
```

**Comprueba**: las 100 reseñas responden 202, el worker las guarda (la línea "faltan 0 de 100") y al reenviar la primera con la misma clave el estado sigue mostrando una sola reseña.

**Evidencia (obligatoria)**: el script guarda su salida en `perf/results/`; cópiala:

```bash
cp "$(ls -t "$REPO_DIR"/perf/results/reviews-async-*.txt | head -1)" ~/evidencias-k8s/11a-resenas-async.txt
```

### 11.2 Atraso en la cola (workers apagados)

**Dónde: LAPTOP. Pegar: bloque completo** (tarda 1 a 2 minutos).

```bash
kubectl -n store scale deploy/store-worker --replicas=0
bash perf/reviews-async.sh 150 &
sleep 60; kubectl -n messaging exec rabbitmq-server-0 -c rabbitmq -- rabbitmqctl list_queues name messages consumers
kubectl -n store scale deploy/store-worker --replicas=2
wait
```

**Comprueba**: con los workers en 0, `reviews.created` acumula mensajes y `consumers 0` (en Grafana se dispara "cola sin consumidores" y "atraso"). Al subir los workers, la cola baja a 0 y el script termina con "faltan 0". Ninguna reseña se pierde.

**Evidencia (obligatoria)**: usa este bloque en lugar del de arriba; es el mismo, pero guarda el estado de la cola cuando está llena. **Pegar: bloque completo.**

```bash
cd "$REPO_DIR"
kubectl -n store scale deploy/store-worker --replicas=0
bash perf/reviews-async.sh 150 &
sleep 60; ev 11b-cola-atraso kubectl -n messaging exec rabbitmq-server-0 -c rabbitmq -- rabbitmqctl list_queues name messages consumers
kubectl -n store scale deploy/store-worker --replicas=2
wait
```

Captura de Grafana con la cola subiendo y bajando → `11c-grafana-cola.png`. **Video (recomendado)** `11-cola.mp4`, de unos 2 min: Grafana o la consola de RabbitMQ mientras la cola sube con los workers en 0 y baja al volver.

### 11.3 Mensaje inválido a la DLQ

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
kubectl -n messaging port-forward svc/rabbitmq 15672:15672 &
echo "usuario: $(kubectl -n messaging get secret rabbitmq-default-user -o jsonpath='{.data.username}' | base64 -d)"
echo "contrasena: $(kubectl -n messaging get secret rabbitmq-default-user -o jsonpath='{.data.password}' | base64 -d)"
```

**Dónde: NAVEGADOR (laptop).** `http://localhost:15672` con el usuario y contraseña que imprimió. Exchanges, `store.events`, sección "Publish message": Routing key `reviews.created`, Payload `{"esto":"no es una resena"}`, **Publish message**. Ve a Queues: `reviews.dlq` tiene 1 mensaje y en Grafana salta "mensajes en la DLQ". Captura. Cierra el port-forward en la terminal con `kill %1`.

**Evidencia (obligatoria)**: la consola de RabbitMQ con `reviews.dlq` en 1 mensaje → `11d-dlq.png`. **Recomendada**: la alerta de DLQ en Grafana → `11e-alerta-dlq.png`. No captures la terminal donde se imprimió la contraseña.

### 11.4 Invalidación de caché con catalog.changed

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
ADMIN=$(grep STORE_ADMIN_API_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2)
curl -s http://tienda.lab/api/products/cheapest | jq '.[1]'
curl -s -u "admin:$ADMIN" -X PUT http://tienda.lab/api/admin/products/ST-002/price -H 'content-type: application/json' -d '{"price":4.10}' | jq
sleep 2; curl -s -D - http://tienda.lab/api/products/cheapest -o /tmp/p.json | grep -i x-cache; jq '.[1]' /tmp/p.json
```

**Comprueba**: el PUT responde `"invalidation": "queued"`; la siguiente lectura trae el precio nuevo (4.10). La caché la invalidó y recalculó el worker (`kubectl -n store logs deploy/store-worker --tail=5` muestra "catalog cache invalidated" y "catalog cache refreshed").

**Evidencia (obligatoria)**: el mismo flujo con otro precio, guardado (la contraseña no se imprime). **Pegar: bloque completo.**

```bash
ev 11f-invalidacion bash -c 'ADMIN=$(grep STORE_ADMIN_API_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2); curl -s http://tienda.lab/api/products/cheapest | jq ".[1]"; curl -s -u "admin:$ADMIN" -X PUT http://tienda.lab/api/admin/products/ST-002/price -H "content-type: application/json" -d "{\"price\":4.15}" | jq; sleep 2; curl -s http://tienda.lab/api/products/cheapest | jq ".[1]"; kubectl -n store logs deploy/store-worker --tail=5'
```

## Parte 12. Seguridad (fase 7, 1 a 2 h)

### 12.1 Pod Security y NetworkPolicies

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
kubectl -n store run intruso --image=busybox --restart=Never --privileged -- sleep 60
kubectl run prueba --image=curlimages/curl:8.11.1 --restart=Never -i --rm -- curl -s -m 5 http://store-api.store.svc.cluster.local:8080/healthz; echo "codigo de salida: $?"
kubectl -n store exec deploy/store-web -- wget -qO- -T 5 http://store-api:8080/healthz
```

**Comprueba**:

1. El primer comando falla con `violates PodSecurity "restricted"`: no se permiten pods privilegiados en la tienda.
2. El segundo (un pod en otro namespace) no llega a la API: termina por tiempo o con código distinto de 0.
3. El tercero (desde web, que sí está permitido) responde `{"status":"alive"}`.

**Evidencia (obligatoria)**: los tres comandos más la lista de políticas, guardados. **Pegar: bloque completo.**

```bash
ev 12a-psa-netpol bash -c 'kubectl -n store run intruso --image=busybox --restart=Never --privileged -- sleep 60; kubectl run prueba --image=curlimages/curl:8.11.1 --restart=Never -i --rm -- curl -s -m 5 http://store-api.store.svc.cluster.local:8080/healthz; echo "codigo de salida: $?"; kubectl -n store exec deploy/store-web -- wget -qO- -T 5 http://store-api:8080/healthz; echo; kubectl get networkpolicy -A'
```

### 12.2 Secretos cifrados y usuarios mínimos

**Dónde: LAPTOP (en `$REPO_DIR`). Pegar: una línea a la vez.**

```bash
head -12 deploy/platform/data/mariadb/secrets.sops.yaml
kubectl -n mariadb get users.k8s.mariadb.com,grants.k8s.mariadb.com
```

**Comprueba**: en Git los valores se ven como `ENC[AES256_GCM,...]`; en el cluster existen `store_app` (solo SELECT/INSERT/UPDATE/DELETE), `store_migrator` y `proxysql_monitor`. En MongoDB, `store_app` solo tiene `readWrite` sobre `store_reviews`; en RabbitMQ, `store-api` solo publica y `store-worker` solo consume.

**Evidencia (obligatoria)**: `ev 12b-usuarios-bd kubectl -n mariadb get users.k8s.mariadb.com,grants.k8s.mariadb.com -o wide`. Los secretos cifrados ya están en `05b`.

### 12.3 TLS, autenticación y límite de peticiones en el Ingress

**Dónde: LAPTOP. Pegar: una línea a la vez.** La primera línea vuelve a cargar la contraseña de administración por si abriste otra terminal desde la Parte 11.

```bash
ADMIN=$(grep STORE_ADMIN_API_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2)
curl -s -o /dev/null -w "sin usuario: %{http_code}\n" -X PUT http://tienda.lab/api/admin/products/ST-002/price -d '{"price":4.25}' -H 'content-type: application/json'
curl -s -o /dev/null -w "con usuario: %{http_code}\n" -u "admin:$ADMIN" -X PUT http://tienda.lab/api/admin/products/ST-002/price -d '{"price":4.25}' -H 'content-type: application/json'
for i in $(seq 1 80); do curl -s -o /dev/null -w "%{http_code}\n" -X POST http://tienda.lab/api/cache/clear; done | sort | uniq -c
echo | openssl s_client -connect tienda.lab:443 -servername tienda.lab 2>/dev/null | openssl x509 -noout -issuer -enddate
```

**Comprueba**: sin usuario `401`, con usuario `200`; de las 80 peticiones POST seguidas, unas responden `200` y el resto `429` (límite de 20 por segundo); el certificado lo emite "Store Lab CA".

**Evidencia (obligatoria)**: las mismas cuatro pruebas, guardadas (la contraseña no se imprime). **Pegar: bloque completo.**

```bash
ev 12c-auth-ratelimit-tls bash -c 'ADMIN=$(grep STORE_ADMIN_API_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2); curl -s -o /dev/null -w "sin usuario: %{http_code}\n" -X PUT http://tienda.lab/api/admin/products/ST-002/price -d "{\"price\":4.25}" -H "content-type: application/json"; curl -s -o /dev/null -w "con usuario: %{http_code}\n" -u "admin:$ADMIN" -X PUT http://tienda.lab/api/admin/products/ST-002/price -d "{\"price\":4.25}" -H "content-type: application/json"; echo "== 80 POST seguidos (codigo y cuantas veces):"; for i in $(seq 1 80); do curl -s -o /dev/null -w "%{http_code}\n" -X POST http://tienda.lab/api/cache/clear; done | sort | uniq -c; echo | openssl s_client -connect tienda.lab:443 -servername tienda.lab 2>/dev/null | openssl x509 -noout -issuer -enddate'
```

### 12.4 Cadena de suministro: firma y SBOM

**Dónde: LAPTOP. Pegar: bloque completo.**

```bash
cosign verify "ghcr.io/${GH_USER,,}/store-api:main" \
  --certificate-identity "https://github.com/$GH_USER/$GH_REPO/.github/workflows/release.yml@refs/heads/main" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com | jq '.[0].optional.Subject'
```

**Comprueba**: imprime la identidad del workflow `release.yml`: la imagen fue firmada por tu CI. El SBOM está en GitHub, Actions, el run de `release`, sección Artifacts (`sbom-store-api.spdx.json`). Dependabot abrirá PRs de actualización en la pestaña Pull requests.

**Opcional (Kyverno, \~600 MB de RAM)**: `flux resume kustomization platform-security`, espera a que quede True, y luego `kubectl apply -f deploy/platform/security/verify-images-policy.yaml`. En modo Audit, `kubectl get policyreport -n store` reporta si cada imagen está firmada.

**Evidencia (obligatoria)**: la verificación de la firma, guardada. **Pegar: bloque completo.**

```bash
ev 12d-cosign bash -c 'cosign verify "ghcr.io/${GH_USER,,}/store-api:main" --certificate-identity "https://github.com/$GH_USER/$GH_REPO/.github/workflows/release.yml@refs/heads/main" --certificate-oidc-issuer https://token.actions.githubusercontent.com | jq ".[0].optional.Subject"'
```

Captura de la sección Artifacts del run de `release` con el SBOM → `12e-sbom.png`. **Recomendada**: captura de los Pull Requests de Dependabot → `12f-dependabot.png` (pueden tardar días en aparecer; si no hay, captura `.github/dependabot.yml` abierto en GitHub).

### 12.5 Auditoría del API server y kube-bench

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM1" 'sudo tail -n 3 /var/lib/rancher/k3s/server/logs/audit.log' | cut -c1-300
kubectl apply -f https://raw.githubusercontent.com/aquasecurity/kube-bench/main/job.yaml
kubectl wait --for=condition=complete job/kube-bench --timeout=5m && kubectl logs job/kube-bench | tail -25
```

**Comprueba**: el log de auditoría tiene líneas JSON con `"kind":"Event"`; kube-bench termina con un resumen `== Summary total ==` de controles PASS/FAIL/WARN (en K3s algunos FAIL son esperables; anótalo en la documentación). Borra el Job: `kubectl delete job kube-bench`.

**Evidencia (obligatoria)**: antes de borrar el Job. **Pegar: una línea a la vez.**

```bash
ev 12g-auditoria bash -c 'ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM1" "sudo tail -n 3 /var/lib/rancher/k3s/server/logs/audit.log" | cut -c1-300'
ev 12h-kube-bench kubectl logs job/kube-bench
```

### 12.6 Wazuh (opcional: necesita \~4 GB de RAM libres)

Hazlo solo si `kubectl top nodes` muestra al menos 4 GB libres entre las dos VM. Si no, en la documentación queda como "diseñado y no desplegado por memoria".

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
cd ~ && git clone https://github.com/wazuh/wazuh-kubernetes.git -b v4.14.10 --depth=1 && cd wazuh-kubernetes
bash wazuh/certs/indexer_cluster/generate_certs.sh
bash wazuh/certs/dashboard_http/generate_certs.sh
sed -i 's#provisioner: .*#provisioner: rancher.io/local-path#' envs/local-env/storage-class.yaml
kubectl apply -k envs/local-env/
kubectl -n wazuh get pods -w
```

Cuando todos estén Running (10 a 15 min), Ctrl+C para salir del `-w`. Luego `kubectl -n wazuh port-forward svc/dashboard 8443:443` y abre `https://localhost:8443`. El usuario es `admin` y la contraseña está (en base64) en `wazuh/secrets/indexer-cred-secret.yaml`; para verla: `grep password: wazuh/secrets/indexer-cred-secret.yaml | awk '{print $2}' | base64 -d; echo`.

Agentes en las VM (las VM son nodos del cluster, así que llegan a las IP internas de los Services). **Dónde: LAPTOP, otra terminal con bash. Pegar: bloque completo.**

```bash
MASTER_IP=$(kubectl -n wazuh get svc wazuh -o jsonpath='{.spec.clusterIP}')
WORKERS_IP=$(kubectl -n wazuh get svc wazuh-workers -o jsonpath='{.spec.clusterIP}')
for ip in $IP_VM1 $IP_VM2; do ssh -i ~/.ssh/k3s_lab "$VM_USER@$ip" "curl -s https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.14.10-1_amd64.deb -o /tmp/agent.deb && sudo WAZUH_MANAGER=$WORKERS_IP WAZUH_REGISTRATION_SERVER=$MASTER_IP dpkg -i /tmp/agent.deb && sudo systemctl enable --now wazuh-agent"; done
```

**Comprueba**: en el dashboard de Wazuh, "Agents" muestra `k3s-vm1` y `k3s-vm2` activos.

Para leer la auditoría de K3s, en cada VM agrega a `/var/ossec/etc/ossec.conf` dentro de `<ossec_config>` la línea `<localfile><log_format>json</log_format><location>/var/lib/rancher/k3s/server/logs/audit.log</location></localfile>` y reinicia con `sudo systemctl restart wazuh-agent`. Si algo de esto falla, no te atores: documéntalo y sigue con la Parte 13.

**Evidencia**: si lo instalas, captura del dashboard de Wazuh con los agentes activos → `12i-wazuh.png` (**obligatoria** en ese caso). Si no cabe, guarda la memoria libre para justificarlo en la documentación: `ev 12-memoria kubectl top nodes`.

## Parte 13. Pruebas de desempeño y resiliencia (fase 8, 4 a 6 h)

Todas las salidas se guardan en `perf/results/` con fecha. Después de cada prueba copia el resultado a la tabla de `docs/RESULTADOS_DESEMPENO.md` (la columna Compose ya está llena con tus resultados de la práctica anterior).

Antes de empezar: cierra el navegador de la laptop, verifica que `bash perf/checks-k8s.sh` dé 0 fallas y abre Grafana en la PC (dashboard RED) para tomar capturas durante las pruebas.

### 13.1 Rendimiento con k6 (corren dentro del cluster, pasando por Traefik)

**Dónde: LAPTOP. Pegar: una línea a la vez.** Espera a que cada una termine antes de pegar la siguiente.

```bash
cd "$REPO_DIR"
bash perf/run-k6.sh smoke
bash perf/run-k6.sh load 10m
bash perf/run-k6.sh stress
bash perf/run-k6.sh spike
bash perf/run-k6.sh cache
bash perf/run-k6.sh soak 20m
```

Duraciones: smoke 30 s, load 10 min, stress 5.5 min, spike 1.5 min, cache 1 min, soak 20 min.

**Comprueba**: cada una termina mostrando el resumen de k6. Los datos que van a la tabla:

- `http_reqs`: total y por segundo (req/s).
- `http_req_duration`: `med` (p50), `p(95)`, `p(99)`.
- `http_req_failed`: porcentaje de errores.
- Arriba, `✓` o `✗` en los thresholds (`p(95)<200`, errores `<1%`).
- En `cache`, compara `http_req_duration{name:miss}` con `{name:hit}` (los ves con `grep -A3 'name:' perf/results/k6-cache-*.txt`).

Mientras corre `soak`, en **otra terminal (con bash)** toma también:

```bash
cd "$REPO_DIR" && bash perf/collect-resources.sh
```

(CPU y memoria de nodos y pods; reemplaza al `docker stats` de la práctica anterior).

**Punto clave para el reporte**: en Compose la prueba de 20 minutos tuvo 10.03 % de errores 502 por agotamiento de puertos. Aquí Nginx usa conexiones persistentes hacia la API (`keepalive 64`), así que esperas 0 % o casi 0 %.

**Si falla**: si el Job no arranca, `kubectl -n perf get pods` y `kubectl -n perf describe pod <pod>`. Si sale `connection refused` a Traefik, revisa `kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik`.

**Evidencia (obligatoria)**: cada resumen de k6 ya queda en `perf/results/k6-*.txt` (se copian al repo en 14.3). Además:

- Durante `load`, captura del dashboard RED → `13b-grafana-carga.png`.
- Durante `soak`, en otra terminal: `ev 13c-recursos bash -c 'kubectl top nodes; kubectl top pods -A --sort-by=memory | head -30'`. Este dato también va en la sección 1 de `docs/IMPLEMENTACION_K8S.md` (memoria por nodo).

### 13.2 Rampa con ApacheBench (misma prueba que en Compose)

**Dónde: LAPTOP.**

```bash
bash perf/run-ab-ramp.sh
```

**Comprueba**: una tabla con 6 filas (10, 25, 50, 100, 200 y 400 concurrentes) con REQ/S, P50, P95 y P99. Es directamente comparable con la tabla de estrés de la práctica anterior (2,249 a 2,961 req/s).

**Evidencia (obligatoria)**: la tabla queda en `perf/results/ab-ramp-*.txt`. **Recomendada**: captura de la tabla en la terminal.

### 13.3 Resiliencia: una falla a la vez

Cada prueba corre la sonda desde la laptop (pasa por la IP virtual, como un usuario), provoca la falla a los 10 segundos y resume disponibilidad, caídas y latencia. Espera 2 minutos entre pruebas y verifica con `kubectl get pods -A | grep -v -E "Running|Completed"` que todo volvió.

**Dónde: LAPTOP. Pegar: una línea a la vez** (cada una dura de 2 a 7 minutos; el número al final son los segundos).

```bash
bash perf/resilience.sh web-pod
bash perf/resilience.sh api-pod
bash perf/resilience.sh traefik-pod
bash perf/resilience.sh proxysql-pod
bash perf/resilience.sh galera-primary 180
bash perf/resilience.sh mongo-primary 180
bash perf/resilience.sh redis-master 180
bash perf/resilience.sh rabbitmq-pod 180
bash perf/resilience.sh worker-all 120
NODE=k3s-vm2 bash perf/resilience.sh node-drain 300
bash perf/resilience.sh node-loss 420
```

Para `node-loss`: cuando el script diga "PRUEBA MANUAL", apaga la VM2 (**Dónde: PC**: `Stop-VM k3s-vm2 -TurnOff` en Hyper-V o `vbox controlvm k3s-vm2 poweroff` en VirtualBox). A la hora que indica el script ("Vuelve a encender el nodo a las ..."), enciéndela (`Start-VM k3s-vm2` / `vbox startvm k3s-vm2 --type headless`). Así pruebas algo que en Compose era imposible: perder una máquina completa.

**Comprueba** en cada resumen: `Disponibilidad`, `Caídas` y `caída más larga`. Lo esperado: web, API y Traefik con 0 a 2 peticiones perdidas; Galera y MongoDB con unos segundos; Redis sin caída larga (antes 32 s: ahora la API sigue leyendo de MariaDB y Sentinel elige otro maestro en \~5 s); worker-all sin errores para el usuario (las reseñas esperan en la cola).

**Si falla**: si después de una prueba algo no vuelve en 5 minutos, `kubectl get pods -A -o wide | grep -v Running` y mándame la salida. Para Galera: `kubectl -n mariadb get mariadb store-galera`.

**Evidencia (obligatoria)**: cada prueba guarda su salida completa (eventos y resumen) en `perf/results/res-<escenario>-<fecha>.txt`; no tienes que copiar nada a mano.

**Video (obligatorio, el más importante de la entrega)** `13-perdida-nodo.mp4`: que se vea la sonda respondiendo, el nodo apagándose, `k3s-vm2` en `NotReady` y la sonda siguiendo con respuestas 200. Se puede hacer todo desde la laptop:

1. Abre **4 terminales con bash** en la laptop, acomodadas para que se vean juntas.
2. Terminal 1: `wf-recorder -f ~/evidencias-k8s/13-perdida-nodo.mp4` (graba la pantalla completa).
3. Terminal 2: `watch -n 5 kubectl get nodes`.
4. Terminal 3: `cd "$REPO_DIR" && bash perf/resilience.sh node-loss 420`.
5. Cuando la terminal 3 diga "PRUEBA MANUAL", en la terminal 4 apaga la VM2 de golpe, como si le quitaras la corriente: `timeout 10 ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM2" 'echo o | sudo tee /proc/sysrq-trigger'`. Es normal que la conexión se corte sin responder. Si prefieres hacerlo en la PC: `Stop-VM k3s-vm2 -TurnOff` o `vbox controlvm k3s-vm2 poweroff`.
6. Mira la terminal 2: en 1 a 2 minutos `k3s-vm2` pasa a `NotReady`, y la terminal 3 sigue mostrando respuestas 200.
7. A la hora que indica la terminal 3 ("Vuelve a encender el nodo a las ..."), en la PC: `Start-VM k3s-vm2` (o `vbox startvm k3s-vm2 --type headless`).
8. Cuando la terminal 3 muestre el RESUMEN, Ctrl+C en la terminal 1 para cerrar el video.

Si el video pesa más de 50 MB, comprime con `ffmpeg` (0.6).

### 13.4 Caos con Chaos Mesh (opcional, recomendado)

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
flux resume kustomization chaos-mesh
flux get kustomizations chaos-mesh --watch
```

Cuando esté True (Ctrl+C), abre **dos terminales con bash**. En la primera arranca la sonda:

```bash
cd "$REPO_DIR" && bash perf/probe.sh -d 240 -n chaos-pod-kill-api
```

En la segunda, enseguida, el experimento:

```bash
cd "$REPO_DIR" && kubectl apply -f perf/chaos/pod-kill-api.yaml; sleep 180; kubectl delete -f perf/chaos/pod-kill-api.yaml
```

Repite con `network-delay-db.yaml` (latencia de 150 ms hacia la base: mira el p95 subir en Grafana) y `stress-cpu-api.yaml` (mira el HPA: `kubectl -n store get hpa -w`). Al terminar, `flux suspend kustomization chaos-mesh` para liberar memoria.

**Evidencia (recomendada)**: cada sonda guarda su resumen en `perf/results/chaos-*-resumen.txt`. Durante `stress-cpu-api.yaml`, en otra terminal: `ev 13g-hpa kubectl -n store get hpa` (que se vea que subieron las réplicas).

### 13.5 Respaldo y restauración

**Dónde: LAPTOP. Pegar: una línea a la vez.** En las líneas con `-w`, cuando veas el estado completo, Ctrl+C.

```bash
kubectl apply -f ops/backup/mariadb-backup.yaml
kubectl -n mariadb get backups.k8s.mariadb.com -w
kubectl apply -f ops/backup/mongodb-backup-job.yaml
kubectl -n mongodb wait --for=condition=complete job/mongo-backup --timeout=5m && kubectl -n mongodb logs job/mongo-backup | tail -3
bash ops/backup/rabbitmq-definitions.sh export perf/results/rabbitmq-definitions.json
```

**Prueba de restauración** (la parte importante). **Pegar: una línea a la vez.**

```bash
kubectl -n mariadb exec store-galera-0 -c mariadb -- mariadb -uroot -p"$(grep MARIADB_ROOT_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2)" -e "DELETE FROM store.products WHERE sku='ST-012'; SELECT COUNT(*) FROM store.products"
kubectl apply -f ops/backup/mariadb-restore.yaml
kubectl -n mariadb get restores.k8s.mariadb.com -w
kubectl -n mariadb exec store-galera-0 -c mariadb -- mariadb -uroot -p"$(grep MARIADB_ROOT_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2)" -e "SELECT COUNT(*) FROM store.products"
```

**Comprueba**: después de borrar, el conteo es 11; después de restaurar, vuelve a 12. Captura. Haz lo mismo con MongoDB borrando una reseña y aplicando `ops/backup/mongodb-restore-job.yaml`.

**Evidencia (obligatoria)**: después de restaurar, guarda el estado de los respaldos y el conteo (el comando no imprime la contraseña). **Pegar: bloque completo.**

```bash
ev 13h-respaldo-restauracion bash -c 'kubectl -n mariadb get backups.k8s.mariadb.com,restores.k8s.mariadb.com; kubectl -n mongodb logs job/mongo-backup | tail -3; kubectl -n mariadb exec store-galera-0 -c mariadb -- mariadb -uroot -p"$(grep MARIADB_ROOT_PASSWORD ~/.config/store-lab/passwords.env | cut -d= -f2)" -e "SELECT COUNT(*) AS productos FROM store.products"'
```

**Recomendada**: captura de la terminal donde se ve el conteo en 11 justo después de borrar.

### 13.6 Corte gradual Compose a Kubernetes (opcional, si la PC tiene RAM)

Necesita el sistema viejo corriendo en la PC con Docker Desktop (unos 8 GB). Solo si el Administrador de tareas muestra al menos 8 GB de memoria libre con las VM encendidas.

1. **Dónde: PC.** En la carpeta del proyecto viejo, `docker compose up -d` y anota la IP de la PC (1.2).
2. **Dónde: LAPTOP.** `sed -i "s/192.168.1.50/<IP de la PC>/" ops/cutover/weighted-routing.yaml && kubectl apply -f ops/cutover/weighted-routing.yaml`
3. **Dónde: LAPTOP.** `bash perf/probe.sh -u http://migracion.lab/api/products/cheapest -d 60 -n corte-90-10` y mira la columna de pods: \~10 % de respuestas vienen de Kubernetes.
4. Cambia los `weight` a 50/50 y luego 0/100, `kubectl apply` y repite la sonda. Al final, `kubectl delete -f ops/cutover/weighted-routing.yaml` y apaga el Compose: HAProxy y Keepalived quedan fuera del camino de producción.

**Evidencia (opcional, si lo haces)**: las sondas `corte-*` quedan en `perf/results/`.

## Parte 14. Documentación y entrega (domingo y lunes)

### 14.1 Qué se entrega

| Pide el profe | Dónde está |
| --- | --- |
| Documentación de la implementación | `docs/IMPLEMENTACION_K8S.md`, `docs/PLAN-ESTADO.md`, `docs/ARQUITECTURA_K8S.md`, `docs/runbooks/` y el PDF `docs/Documentacion_Implementacion_K8s.pdf` (14.4) |
| Repositorio del proyecto | `https://github.com/<tu usuario>/distributedsystems-k8s` (público) |
| Resultados de las pruebas de desempeño | `docs/RESULTADOS_DESEMPENO.md`, `docs/evidencias/resultados/` y los videos (enlaces en `docs/evidencias/README.md`) |

### 14.2 Completar los documentos

Hay tres documentos con huecos marcados `[completar]` o **[EVIDENCIA]**:

1. `docs/RESULTADOS_DESEMPENO.md`: la columna K3s, con los números de la Parte 13.
2. `docs/IMPLEMENTACION_K8S.md`: la tabla Participación, la memoria por nodo (evidencia 13c), la fila de Wazuh, los problemas encontrados y las conclusiones.
3. `docs/PLAN-ESTADO.md`: las celdas de Wazuh y del corte gradual (Hecho u Opcional, no hecho).

Lo más rápido: mándame la evidencia y yo lleno los tres y armo el PDF. **Dónde: LAPTOP. Pegar: bloque completo.**

```bash
cd ~ && tar czf evidencias-k8s.tar.gz --exclude='*.mp4' evidencias-k8s -C "$REPO_DIR" perf/results
ls -lh ~/evidencias-k8s.tar.gz
```

Adjúntalo en este chat desde el navegador de la laptop (clip, elige `evidencias-k8s.tar.gz` de tu carpeta personal) y dime qué hizo cada uno para la tabla Participación. Te devuelvo los tres `.md` llenos y el PDF.

### 14.3 Juntar la evidencia en el repo

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
cd "$REPO_DIR" && mkdir -p docs/evidencias/resultados
cp ~/evidencias-k8s/*.txt ~/evidencias-k8s/*.png docs/evidencias/ 2>/dev/null; cp ~/evidencias-k8s/pc/*.png docs/evidencias/ 2>/dev/null; rm -f docs/evidencias/00-prueba.txt
cp perf/results/*.txt perf/results/*.csv docs/evidencias/resultados/ 2>/dev/null
grep -rl -E 'ghp_|github_pat_|AGE-SECRET-KEY|_PASSWORD=' docs/evidencias || echo "sin secretos"
du -sh docs/evidencias; ls docs/evidencias | wc -l
```

**Comprueba**: la penúltima línea dice `sin secretos`. Si en su lugar imprime un archivo, ábrelo con `nano`, borra la línea con el secreto (o borra el archivo) y repite esa línea.

Después marca en el índice lo que sí tienes: `nano docs/evidencias/README.md`, cambia `[ ]` por `[x]` en cada fila y llena la fecha de ejecución. Las filas que no hiciste (por ejemplo Wazuh) bórralas.

### 14.4 Videos y PDF

**Videos.** **Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
ls -lh ~/evidencias-k8s/*.mp4 ~/evidencias-k8s/pc/*.mp4 2>/dev/null
find ~/evidencias-k8s -name '*.mp4' -size -50M -exec cp {} "$REPO_DIR/docs/evidencias/" \;
```

Los que pesan menos de 50 MB quedan en el repo. Los más grandes: comprímelos (0.6) y repite, o súbelos a Google Drive ("Cualquier persona con el enlace") o a YouTube ("No listado") y pega el enlace en `docs/evidencias/README.md`, en la línea "Los videos que pesan más de 50 MB".

**PDF.** Lo genero yo con los documentos y las capturas (14.2). Cuando lo descargues del chat: `cp ~/Descargas/Documentacion_Implementacion_K8s.pdf "$REPO_DIR/docs/"` (o `~/Downloads`). Guárdalo también en la laptop con los videos, para mostrarlos sin internet en la universidad.

### 14.5 Qué queda en GitHub y quién lo sube

Todo se sube **desde la laptop, con bash**. Desde la PC no se sube nada: la PC solo corre las VM y el Nagios.

| Qué | Dónde en el repo | Quién y cuándo |
| --- | --- | --- |
| Código, OpenTofu, manifiestos, workflows, scripts | raíz del repo | Ya subido en 5.8 |
| Commits de Flux (instalación y actualización de imágenes) | `clusters/dev/flux-system`, `deploy/overlays/dev` | Flux, solo |
| Estado remoto de OpenTofu | `infra/terraform/envs/dev/backend.tf` | Tú, en 6.5 |
| Documentación llena | `docs/*.md` | Yo te paso los archivos (14.2); tú los copias a `docs/` |
| Evidencia | `docs/evidencias/` | Tú, en 14.3 y 14.4 |
| PDF final | `docs/Documentacion_Implementacion_K8s.pdf` | Yo lo genero; tú lo copias (14.4) |
| Versión `v1.0.0` y rama `release` | tag y rama | Tú, en 14.6 |

Lo que **nunca** se sube: `terraform.tfstate`, `terraform.tfvars`, `~/.config/sops/age/keys.txt`, `passwords.env`, `token.env` y el kubeconfig. El `.gitignore` ya los excluye; 14.6 lo comprueba antes del commit.

Al profe le mandas el enlace del repo. Como es público, no hace falta invitarlo.

### 14.6 Versión final y promoción a prod

Antes, revisa que no se cuele nada sensible. **Dónde: LAPTOP:**

```bash
cd "$REPO_DIR" && git add -A -n | grep -E 'tfstate|tfvars\b|keys.txt|passwords.env|token.env|k3s-lab.yaml' || echo "nada sensible"
```

**Comprueba**: dice `nada sensible`. Si lista un archivo, no sigas y avísame. **Si no, sigue**:

**Dónde: LAPTOP (en `$REPO_DIR`). Pegar: una línea a la vez.**

```bash
git pull --rebase && git add -A && git commit -m "Documentacion y resultados" && git push
git tag v1.0.0 && git push origin v1.0.0
gh run watch
git checkout -b release && git push -u origin release && git checkout main
```

El tag dispara `release` y publica las imágenes `v1.0.0`; la rama `release` es la que seguiría `clusters/prod` (promoción por Pull Request de `main` a `release`).

### 14.7 Lista final antes de entregar

- [ ] `bash perf/checks-k8s.sh` con 0 fallas (captura).
- [ ] Workflows `ci` y `release` en verde en el último commit.
- [ ] `flux get kustomizations` todo True.
- [ ] Tabla de resultados llena.
- [ ] Emiliano aceptó la invitación al repo.
- [ ] No hay secretos en claro: `git grep -n -i -E "password|token" -- ':!*.sops.yaml' ':!docs' ':!*.md' | head` no muestra contraseñas reales.

* [ ] Mensaje al profe enviado (Apéndice C) y su respuesta anotada.
* [ ] `docs/evidencias/README.md` con las casillas marcadas, la fecha y los enlaces de los videos.
* [ ] Sin huecos: `grep -n "\[completar" docs/IMPLEMENTACION_K8S.md docs/PLAN-ESTADO.md docs/RESULTADOS_DESEMPENO.md docs/evidencias/README.md` no muestra nada.
* [ ] El PDF en `docs/`, y una copia en la laptop junto con los videos para la universidad.

## Parte 15. Apagar y encender el laboratorio cada día

### Apagar (en este orden)

**Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
ssh -i ~/.ssh/k3s_lab "$LAPTOP_USER@$IP_LAPTOP" 'sudo systemctl stop k3s'
ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM2" 'sudo systemctl stop k3s && sudo poweroff'
ssh -i ~/.ssh/k3s_lab "$VM_USER@$IP_VM1" 'sudo systemctl stop k3s && sudo poweroff'
sudo /usr/local/bin/k3s-killall.sh
```

Luego en la terminal de `systemd-inhibit`, Ctrl+C. Ya puedes apagar la PC y la laptop.

### Encender

1. **PC**: enciende y arranca las VM: Hyper-V `Start-VM k3s-vm1,k3s-vm2`; VirtualBox `vbox startvm k3s-vm1 --type headless; vbox startvm k3s-vm2 --type headless` (en una PowerShell nueva, primero `Set-Alias vbox "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"`).
2. **Laptop**: K3s arranca solo con el sistema. Abre la terminal del `systemd-inhibit` (2.4).
3. Espera 3 minutos y comprueba. **Dónde: LAPTOP. Pegar: una línea a la vez.**

```bash
bash
kubectl get nodes
flux get kustomizations
cd "$REPO_DIR" && bash perf/checks-k8s.sh
```

Galera necesita unos minutos para recuperarse después de un apagado completo (el operador lo hace solo). Si a los 10 minutos `store-galera` sigue sin Ready, mándame `kubectl -n mariadb get mariadb store-galera -o yaml | grep -A20 status:`.

**Para liberar la RAM de la laptop sin apagarla**: `sudo systemctl stop k3s && sudo /usr/local/bin/k3s-killall.sh`. El cluster sigue con las 2 VM. Para volver: `sudo systemctl start k3s`.

### Antes de ir a la universidad (solo con la laptop)

El cluster vive en tu casa: en la universidad la laptop está en otra red y no llega a las VM ni a `tienda.lab`. Lo que muestras allá es la evidencia: el repo, el PDF y los videos.

1. **La noche anterior**: haz 14.3 a 14.6 y comprueba en GitHub (desde el navegador) que el repo tiene `docs/evidencias/` y el PDF.
2. **En la laptop, sin depender de internet**: deja en una carpeta el PDF y los videos (por ejemplo `~/entrega-k8s/`) y ábrelos una vez para confirmar que se ven.
3. **Antes de salir**, para que K3s no gaste batería intentando hablar con las VM: `sudo systemctl stop k3s && sudo /usr/local/bin/k3s-killall.sh`. Si dejas la PC encendida, el cluster sigue funcionando en casa con 2 de 3 nodos (es justo la tolerancia a fallas que demuestra la prueba 13.3).
4. **Al volver**: `sudo systemctl start k3s` y en 2 a 3 minutos `kubectl get nodes` muestra `k3s-laptop` en `Ready` otra vez, sin hacer nada más.

Si el profe quiere verlo en vivo desde la universidad, haría falta una VPN hacia tu casa (por ejemplo Tailscale en la VM1 y en la laptop). Avísame con tiempo si lo pide.

## Apéndice A. Problemas frecuentes

| Síntoma | Qué revisar | Arreglo |
| --- | --- | --- |
| `kubectl` dice `The connection to the server ... was refused` | `echo $KUBECONFIG`; ¿está encendida la VM1? | `source ~/.config/store-lab/lab.env`; enciende la VM1 (es la dirección del kubeconfig). Si la VM1 está apagada a propósito: `sed -i "s#$IP_VM1#$IP_VM2#" ~/.kube/k3s-lab.yaml`. |
| Un nodo `NotReady` | `kubectl describe node <nodo>` (lee la parte final, "Conditions" y "Events"); en el nodo `sudo journalctl -u k3s -n 50` | Hora desincronizada (`timedatectl`), Wi-Fi caído, laptop suspendida. |
| Pods `Pending` | `kubectl describe pod` (Events) | Falta de memoria: `kubectl top nodes`; baja réplicas o apaga lo opcional (Chaos Mesh, Kyverno, Wazuh). |
| Pods `CrashLoopBackOff` | `kubectl logs <pod> --previous` | Lee el error; casi siempre una dependencia aún no lista. Mándamelo. |
| `git push` rechazado (`fetch first`) | Flux hizo un commit | `git pull --rebase && git push` |
| La tienda no abre desde la laptop pero sí desde la PC | `ping $IP_VIP` desde la laptop | El Wi-Fi no aprende la IP virtual: `sudo ip neigh flush all` y reintenta. |
| Flux no aplica un cambio | `flux get sources git` (revisión) | `flux reconcile source git flux-system` |
| Grafana sin datos | `kubectl -n observability logs deploy/otel-gateway --tail=30` | Si hay errores de exportación, reinicia `kubectl -n observability rollout restart deploy/lgtm deploy/otel-gateway`. |
| `HPA` con `<unknown>` | `kubectl top pods -n store` | metrics-server tarda unos minutos al arrancar. |
| Disco lleno en una VM | `ssh ... df -h /` | `sudo k3s crictl rmi --prune` borra imágenes sin uso. |

## Apéndice B. Comandos rápidos

**Dónde: LAPTOP.** Son de consulta: pega el que necesites, uno a la vez.

```bash
bash                                    # siempre primero
kubectl get nodes -o wide               # nodos
kubectl get pods -A -o wide             # todo lo que corre y en qué nodo
flux get kustomizations                 # estado de GitOps
flux reconcile kustomization apps --with-source   # aplicar ya lo último de Git
k9s                                     # interfaz de terminal para explorar el cluster (q para salir)
kubectl -n store logs deploy/store-api --tail=50
kubectl top nodes; kubectl top pods -A --sort-by=memory
bash perf/checks-k8s.sh                 # verificación completa
```

## Apéndice C. Cómo explicarle al profe dónde están los nodos

El cluster tiene 3 nodos reales en 2 computadoras físicas, las dos tuyas (la PC con 2 VM y la laptop); la Mac de Emiliano no tiene nodo porque tiene 8 GB de RAM. Explícalo antes de entregar y pregunta si así es válido: el profe ya respondió que k3d en una sola computadora solo vale si trabajas solo.

**Lo que sí cumples**, que es lo que el profe quería evitar con esa respuesta: no es k3d ni contenedores en una sola máquina. Son 3 sistemas operativos independientes, cada uno con su IP en la red de tu casa (cable y Wi-Fi), con etcd en HA, y la prueba de pérdida de nodo apaga una máquina de verdad.

**Lo que no cumples al pie de la letra**: "un nodo en cada computadora" del equipo. No lo escondas; dilo tú primero, con la razón técnica.

**Cuándo y dónde**: hoy o mañana, por el mismo canal de Discord donde preguntaron lo de k3d, para tener la respuesta antes del 30/11.

**Mensaje sugerido** (cópialo y ajústalo):

> Profe, buenas tardes. Una consulta sobre los nodos K3s del proyecto; somos el equipo de Emiliano Burgos y Alexis Castillo. El cluster quedó con 3 nodos server (etcd en HA) repartidos en 2 computadoras físicas conectadas por la red: dos máquinas virtuales Ubuntu en la PC de Alexis (por cable) y la laptop de Alexis con Linux (por Wi-Fi). No usamos k3d: cada nodo es un sistema propio con su IP en la red, y la prueba de pérdida de nodo apaga una máquina completa. La computadora de Emiliano es una Mac con 8 GB de RAM y no alcanza para un nodo con etcd y una réplica de cada base de datos (a cada VM le dimos 10 GB). ¿Es válido así, o necesita que haya un nodo en la Mac de Emiliano?

Si están dispuestos a hacerlo, agrega al final: "Si hace falta, la agregamos como nodo agent ligero". **Si el profe dice que no es válido**, avísame enseguida: la salida es unir la Mac de Emiliano como nodo agent con una VM Linux pequeña, y eso requiere que Emiliano lleve su Mac a tu casa (tiene que estar en la misma red que la PC).

**En la documentación** ya está escrito: `docs/IMPLEMENTACION_K8S.md`, sección 1 "Equipo, computadoras y nodos", explica por qué 3 servers, por qué no la Mac y la limitación de que la PC aloja 2 nodos. Completa ahí la tabla Participación con lo que hizo cada uno. Si Emiliano corre el Nagios externo desde su Mac (10.3), anótalo: su computadora participa como monitor externo del cluster, aunque no sea nodo.

No digas que hay un nodo en la Mac ni que todo corre en una sola máquina: ninguna de las dos cosas es cierta, y la evidencia (06b y el video 13) muestra lo que sí es.
