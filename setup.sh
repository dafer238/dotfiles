#!/bin/bash

# Dotfiles setup script for Linux
# This script symlinks config files from ~/dev/configs to their expected locations.

set -e

DOTFILES_DIR="$HOME/dev/configs"

# Symlink mappings: source -> destination
declare -A SYMLINKS=(
    ["$DOTFILES_DIR/config"]="$HOME/.config/ghostty/config"
    ["$DOTFILES_DIR/.zshrc"]="$HOME/.zshrc"
    ["$DOTFILES_DIR/.tmux.conf"]="$HOME/.tmux.conf"
    ["$DOTFILES_DIR/tmux/status.sh"]="$HOME/.config/tmux/status.sh"
    ["$DOTFILES_DIR/starship.toml"]="$HOME/.config/starship.toml"
    ["$DOTFILES_DIR/nvim"]="$HOME/.config/nvim"
    ["$DOTFILES_DIR/zed"]="$HOME/.config/zed"
    ["$DOTFILES_DIR/sioyek/keys_user.config"]="$HOME/.config/sioyek/keys_user.config"
    ["$DOTFILES_DIR/sioyek/sioyek-inverse-search"]="$HOME/.local/bin/sioyek-inverse-search"
)

echo "Setting up dotfiles..."

for SRC in "${!SYMLINKS[@]}"; do
    DEST="${SYMLINKS[$SRC]}"
    DEST_DIR=$(dirname "$DEST")

    # Create destination directory if it doesn't exist
    if [ ! -d "$DEST_DIR" ]; then
        echo "Creating directory: $DEST_DIR"
        mkdir -p "$DEST_DIR"
    fi

    # Remove existing file/symlink if present
    if [ -e "$DEST" ] || [ -L "$DEST" ]; then
        echo "Removing existing: $DEST"
        rm -rf "$DEST"
    fi

    # Create symlink
    echo "Linking $SRC -> $DEST"
    ln -s "$SRC" "$DEST"
done

# sioyek prefs: generated from a template instead of symlinked. The inverse
# search path depends on $HOME, and the library tool (scripts/library) rewrites
# this file's shared_database_path line per machine, which would break a symlink.
SIOYEK_TEMPLATE="$DOTFILES_DIR/sioyek/prefs_user.config"
SIOYEK_PREFS="$HOME/.config/sioyek/prefs_user.config"
if [ -f "$SIOYEK_TEMPLATE" ]; then
    echo "Writing $SIOYEK_PREFS"
    # Keep this machine's shared_database_path line, if any
    SIOYEK_DB=$(grep -E '^[[:space:]]*shared_database_path[[:space:]]' "$SIOYEK_PREFS" 2>/dev/null | tail -n1 || true)
    SIOYEK_CMD="$HOME/.local/bin/sioyek-inverse-search \"%1\" \"%2\""
    TEMPLATE=$(<"$SIOYEK_TEMPLATE")
    mkdir -p "$(dirname "$SIOYEK_PREFS")"
    rm -f "$SIOYEK_PREFS"
    {
        printf '%s\n' "${TEMPLATE//@INVERSE_SEARCH_COMMAND@/"$SIOYEK_CMD"}"
        if [ -n "$SIOYEK_DB" ]; then printf '%s\n' "$SIOYEK_DB"; fi
    } > "$SIOYEK_PREFS"
fi

echo "Dotfiles setup complete!"
