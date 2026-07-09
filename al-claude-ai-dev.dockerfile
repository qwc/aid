FROM archlinux:latest

RUN pacman-key --init

RUN pacman --noconfirm -Sy && \
    pacman --noconfirm -S reflector && \
    reflector -l 5 -p https --save /etc/pacman.d/mirrorlist && \
    pacman -Su --noconfirm && \
    rm -rf /var/cache/pacman/pkg

RUN pacman --noconfirm -S \
    ctags \
    fzf \
    gcc \
    git \
    go \
    graphviz \
    make \
    npm \
    plantuml \
    powerline \
    powerline-fonts \
    tmux \
    tree \
    vim \
    vim-powerline \
    wget \
    which \
    zsh \
    openssh \
    libxrandr libxcomposite libxcursor libxdamage libxfixes libxi gtk3 atkmm alsa-lib \
    pkgconf \
    poppler \
    ansible-core ansible-lint \
    python \
    docker docker-compose docker-buildx \
    && rm -rf /var/cache/pacman/pkg

RUN npm install -g "@executeautomation/playwright-mcp-server"

RUN useradd -m qwc
