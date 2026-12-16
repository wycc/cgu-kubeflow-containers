#!/bin/bash

echo "--------------------Starting up--------------------"

if [ -d /var/run/secrets/kubernetes.io/serviceaccount ]; then
  while ! curl -s -f http://127.0.0.1:15020/healthz/ready; do sleep 1; done
fi

echo "Checking if we want to sleep infinitely"
if [[ -z "${INFINITY_SLEEP}" ]]; then
  echo "Not sleeping"
else
  echo "--------------------zzzzzz--------------------"
  sleep infinity
fi

# /etc/shadow is reset with the container, so restore jovyan's password from the hash that save-jovyan-password
# stored in the home directory after the last password change. Only jovyan's own password is taken from the file.
password_hash=$(runuser -u jovyan -- cat /home/jovyan/.password-hash 2>/dev/null)
case "$password_hash" in
  '') ;;
  *[!A-Za-z0-9./\$]*) echo "ERROR: /home/jovyan/.password-hash is not a password hash; jovyan keeps the default password" >&2 ;;
  *) usermod -p "$password_hash" jovyan || echo "ERROR: could not restore jovyan's password" >&2 ;;
esac
# remote-desktop V1.2.0 kept root-owned copies of /etc/passwd and /etc/shadow in the home directory; they are not used
for f in /home/jovyan/passwd /home/jovyan/shadow; do
  if [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -c %u "$f")" = 0 ]; then
    rm -f "$f"
  fi
done

# The desktop session (VNC, xfce and the apps started from it) and the file manager run as DESKTOP_USER: jovyan in
# remote-desktop and remote-desktop-eng, which set it in their Dockerfile, and root where it is not set
# (remote-desktop-ros, whose jovyan cannot use sudo). Files that the desktop user works with in the home directory
# are created as that user.
DESKTOP_USER=${DESKTOP_USER:-root}
as_desktop_user() {
  if [ "$DESKTOP_USER" = root ]; then "$@"; else runuser -u "$DESKTOP_USER" -- "$@"; fi
}
# A new home volume can belong to root, and the desktops of earlier images ran as root and left root-owned files in
# the home directory, which the desktop user could not change. Hand these over to the desktop user. The first two
# levels are checked first, so that later starts do not walk the whole home directory.
if [ "$DESKTOP_USER" != root ] && [ -n "$(find /home/jovyan -xdev -maxdepth 2 -user 0 -print -quit)" ]; then
  echo "Handing root-owned files in /home/jovyan over to $DESKTOP_USER"
  find /home/jovyan -xdev -user 0 -exec chown -h "$DESKTOP_USER:$(id -gn "$DESKTOP_USER")" {} + \
    || echo "ERROR: could not hand all root-owned files in /home/jovyan over to $DESKTOP_USER" >&2
fi

test -z "$GIT_EXAMPLE_NOTEBOOKS" || as_desktop_user git clone "$GIT_EXAMPLE_NOTEBOOKS"

# conda init only creates the shell startup files, so that the changes users make to them are kept
if conda --help > /dev/null 2>&1; then
    [ -e $HOME/.bashrc ] || as_desktop_user conda init bash
    [ -e $HOME/.zshrc ] || as_desktop_user conda init zsh
fi

# Configure the language
if [ -n "${KF_LANG}" ]; then
    if [ "${KF_LANG}" = "en" ]; then
        export LANG="en_US.utf8"
    else
        export LANG="fr_CA.utf8"
        #  User's browser lang is set to french, open jupyterlab in french (fr_FR)
        if [ "${DEFAULT_JUPYTER_URL}" != "/rstudio" ]; then
          export LANG="fr_FR"
          lang_file="$HOME/.jupyter/lab/user-settings/@jupyterlab/translation-extension/plugin.jupyterlab-settings"
          mkdir -p "$(dirname "${lang_file}")" && touch $lang_file
          ( echo    '{'
            echo     '   // Langue'
            echo     '   // @jupyterlab/translation-extension:plugin'
            echo     '   // Paramètres de langue.'
            echo  -e '   // ****************************************\n'
            echo     '   // Langue locale'
            echo     '   // Définit la langue d'\''affichage de l'\''interface. Exemples: '\''es_CO'\'', '\''fr'\''.'
            echo     '   "locale": "'${LANG}'"'
            echo     '}'
          ) > $lang_file
        fi
    fi

    # VS-Code i18n stuff
    if [ "${KF_LANG}" = "fr" ]; then
        export LANG="fr_FR.UTF-8"
        export LANGUAGE="fr_FR.UTF-8"
        export LC_ALL="fr_FR.UTF-8"
        #Set the locale for vscode
        mkdir -p $HOME/.vscode
        jq -e '.locale="fr"' $HOME/.vscode/argv.json > /tmp/file.json.tmp
        mv /tmp/file.json.tmp $HOME/.vscode/argv.json
    fi
fi

echo "language has been configured"


# Configure KFP multi-user
if [ -n "${NB_NAMESPACE}" ]; then
as_desktop_user mkdir -p $HOME/.config/kfp
as_desktop_user tee $HOME/.config/kfp/context.json > /dev/null <<EOF
{"namespace": "${NB_NAMESPACE}"}
EOF
fi

echo "KFP multi-user has been configured"

# /opt/conda/envs links to this directory (see ∞_CMD_remote-desktop.Dockerfile); a new home volume does not have it
as_desktop_user mkdir -p $HOME/envs
# Create desktop shortcuts
if [ -d $RESOURCES_PATH/desktop-files ]; then
    as_desktop_user mkdir -p ~/.local/share/applications/ $HOME/Desktop
    echo find $RESOURCES_PATH/desktop-files/ $HOME/Desktop/
    as_desktop_user find $RESOURCES_PATH/desktop-files/ -type f -iname "*.desktop" -exec cp {} $HOME/Desktop/ \;
    as_desktop_user rsync $RESOURCES_PATH/desktop-files/.config/ $HOME/.config/
    as_desktop_user find $HOME/Desktop -type f -iname "*.desktop" -exec chmod +x {} \;
    as_desktop_user mkdir -p $HOME/.config/xfce4/xfconf/xfce-perchannel-xml/
    as_desktop_user cp /opt/install/desktop-files/.config/xfce4/xfce4-panel.xml $HOME/.config/xfce4/xfconf/xfce-perchannel-xml/

    if [ -d /opt/lampp/ ]; then
        # 確保 $HOME/lampp/ 存在
        mkdir -p $HOME/lampp
        # 對於 logs 資料夾
        if [ -d /opt/lampp/logs/ ]; then
            if [ ! -d "$HOME/lampp/logs" ]; then
                cp -a /opt/lampp/logs $HOME/lampp
            fi
            mv /opt/lampp/logs /opt/lampp/logs.old
            ln -sfT $HOME/lampp/logs/ /opt/lampp/logs
        fi
        # 對於 phpmyadmin 資料夾
        if [ -d /opt/lampp/phpmyadmin/ ]; then
            if [ ! -d "$HOME/lampp/phpmyadmin" ]; then
                cp -a /opt/lampp/phpmyadmin $HOME/lampp
            fi
            mv /opt/lampp/phpmyadmin /opt/lampp/phpmyadmin.old
            ln -sfT $HOME/lampp/phpmyadmin/ /opt/lampp/phpmyadmin
        fi
        # 對於 temp 資料夾
        if [ -d /opt/lampp/temp/ ]; then
            if [ ! -d "$HOME/lampp/temp" ]; then
                cp -a /opt/lampp/temp $HOME/lampp
            fi
            mv /opt/lampp/temp /opt/lampp/temp.old
            ln -sfT $HOME/lampp/temp/ /opt/lampp/temp
        fi
        # 對於 var 資料夾
        if [ -d /opt/lampp/var/ ]; then
            if [ ! -d "$HOME/lampp/var" ]; then
                cp -a /opt/lampp/var $HOME/lampp
            fi
            mv /opt/lampp/var /opt/lampp/var.old
            ln -sfT $HOME/lampp/var/ /opt/lampp/var
        fi
    fi
    if [ -d /opt/catkin_ws/ ]; then
        . /opt/ros/noetic/setup.bash
        if [ ! -d $HOME/catkin_ws ]; then
            mkdir -p $HOME/catkin_ws
            mv /opt/catkin_ws/src $HOME/catkin_ws
            mv /opt/catkin_ws/devel $HOME/catkin_ws
            mv /opt/catkin_ws/build $HOME/catkin_ws
            cd $HOME/catkin_ws && catkin_make
            echo "source ~/catkin_ws/devel/setup.bash" >> ~/.bashrc
            cd $HOME/catkin_ws && catkin_make && . devel/setup.bash
            echo "export TURTLEBOT3_MODEL=waffle_pi" >> ~/.bashrc
            echo "export CUDA_CACHE_MAXSIZE=4294967296" >> ~/.bashrc
        fi
    fi
fi

export NB_NAMESPACE=$(echo $NB_PREFIX | awk -F '/' '{print $3}')
export JWT="$(echo /var/run/secrets/kubernetes.io/serviceaccount/token)"

# Revert, is causing issues
#export PIP_REQUIRE_VIRTUALENV=true
#echo "Checking if Python venv exists"
#if [[ -d "base-python-venv" ]]; then
#  echo "Base python venv exists, not going to create again"
#else
#  echo "Creating python venv"
#  python3 -m venv $HOME/base-python-venv
#  echo "adding include-system-site-packages"
#fi

echo "Checking for .condarc file in hom directory"
if [[ -f "$HOME/.condarc" ]]; then
  echo ".condarc file exists, not going to do anything"
else
  echo "Creating basic .condarc file"
  printf 'envs_dirs:\n  - $HOME/.conda/envs\n' | as_desktop_user tee $HOME/.condarc > /dev/null
fi

# The input method (ibus) is started from xfce's xinitrc. xstartup adds it there when the desktop runs as root;
# for other desktop users it is added here, because only root can change the file.
ibus_xinitrc='86a export XMODIFIERS=@im=ibus\nexport GTK_IM_MODULE=ibus\nexport QT_IM_MODULE=ibus\nibus-daemon -dxr\nsleep 5s'
[ "$DESKTOP_USER" = root ] || sed -i "$ibus_xinitrc" /etc/xdg/xfce4/xinitrc
as_desktop_user mkdir -p $HOME/.vnc
[ -f $HOME/.vnc/xstartup ] || {
    as_desktop_user tee $HOME/.vnc/xstartup > /dev/null <<EOF
#!/bin/sh

unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
[ -w /etc/xdg/xfce4/xinitrc ] && sed -i '$ibus_xinitrc' /etc/xdg/xfce4/xinitrc
startxfce4 &


# Makes an unbelievable difference in speed
(sleep 10 && xdg-settings set default-web-browser firefox.desktop) &
(sleep 10 && xfconf-query -c xfwm4 -p /general/use_compositing -s false && dconf write /org/gnome/terminal/legacy/profiles/custom-command "'/bin/bash'") &
EOF
    as_desktop_user chmod +x $HOME/.vnc/xstartup
}

mkdir -p /tmp/vnc-socket/
chown $DESKTOP_USER /tmp/vnc-socket/
VNC_SOCKET=$(as_desktop_user mktemp /tmp/vnc-socket/vnc-XXXXXX.sock)
trap "rm -f $VNC_SOCKET" EXIT
as_desktop_user vncserver -SecurityTypes None -rfbunixpath $VNC_SOCKET -geometry 1680x1050 :1
cat $HOME/.vnc/*.log

(socat -d -d PTY,link=/dev/ttyS0,waitslave,echo=0,raw,unlink-close=0 TCP-LISTEN:5680,reuseaddr,fork) &
(/usr/bin/python3 /usr/local/bin/websockify --cert /opt/novnc/utils/self.pem 5679 127.0.0.1:5680) &


echo "novnc has been configured, launching novnc"
#TODO: Investigate adding vscode extensions to be persisted
# Launch noVNC
(
    # cd /tmp/novnc/
    cd /opt/novnc/
    ./utils/novnc_proxy --web $(pwd) --heartbeat 30 --vnc --unix-target=$VNC_SOCKET --listen 5678
) &

NB_PREFIX=${NB_PREFIX:-/vnc}
sed -i "s~\${NB_PREFIX}~$NB_PREFIX~g" /etc/nginx/nginx.conf

# start php service, and tinyfilemanager
# The file manager writes files as the desktop user
[ "$DESKTOP_USER" = root ] || sed -i "s/^user = root$/user = $DESKTOP_USER/; s/^group = root$/group = $(id -gn "$DESKTOP_USER")/" /etc/php/*/fpm/pool.d/www.conf
# Start whichever php-fpm version is installed
php_fpm_started=false
for php_fpm in /etc/init.d/php*-fpm; do
    [ -x "$php_fpm" ] || continue
    if service "$(basename "$php_fpm")" start; then
        php_fpm_started=true
    else
        echo "ERROR: failed to start $(basename "$php_fpm")" >&2
    fi
done
$php_fpm_started || echo "ERROR: no php-fpm service started; the file manager will not work" >&2
mv /var/www/html/index.php $HOME/index.php

# fix home folder permission
# chown jovyan:users $HOME/*

# openssh-server is installed in remote-desktop but not in remote-desktop-ros
if [ -x /etc/init.d/ssh ]; then
    # The image has no SSH host keys. Each notebook keeps its own in ~/.ssh/host-keys, so clients see the same
    # keys after a restart or an image upgrade. A key missing there, or not usable by sshd, is created and saved.
    # To change a key, replace or delete its file there and restart the notebook. Files are read as root (they may
    # have been put there from the desktop terminal, which runs as root) or else as jovyan, and saved as jovyan,
    # as the password hash is, for volumes that do not let root read or write (NFS with root_squash).
    host_keys=/home/jovyan/.ssh/host-keys
    for type in rsa ecdsa ed25519; do
        key=/etc/ssh/ssh_host_${type}_key
        rm -f $key $key.pub
        (umask 077 && { cat $host_keys/ssh_host_${type}_key || runuser -u jovyan -- cat $host_keys/ssh_host_${type}_key; } > $key 2>/dev/null)
        ssh-keygen -y -P '' -f $key < /dev/null > $key.pub 2>/dev/null && continue
        [ -s $key ] && echo "ERROR: $host_keys/ssh_host_${type}_key is not a key without a passphrase; replacing it with a new key" >&2
        rm -f $key $key.pub
        ssh-keygen -q -t $type -N '' -f $key < /dev/null
        runuser -u jovyan -- sh -c "umask 077 && mkdir -p $host_keys && cat > $host_keys/ssh_host_${type}_key.tmp && mv -f $host_keys/ssh_host_${type}_key.tmp $host_keys/ssh_host_${type}_key" < $key \
            || echo "ERROR: could not save the SSH host key in $host_keys; it changes at the next start" >&2
    done
    /etc/init.d/ssh start
    # show the ssh nodePort on the desktop. kubectl keeps its caches in $HOME/.kube; HOME=/root keeps them out of the
    # home directory, where root-owned files would block the desktop user's own kubectl.
    SSH_PORT=$(HOME=/root kubectl get svc $(echo $HOSTNAME | cut -d- -f1)-ssh-service -o=jsonpath="{.spec.ports[*].nodePort}" 2>/dev/null)
    rm -rf $HOME/Desktop/ssh_port_is_*
    if [ -n "$SSH_PORT" ]; then
        as_desktop_user mkdir -p $HOME/Desktop/ssh_port_is_$SSH_PORT
    fi
fi

nginx
wait
