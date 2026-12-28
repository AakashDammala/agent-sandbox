# Tab completion for asb (agent-sandbox). install.sh links it into
# ~/.local/share/bash-completion/completions/asb, where bash-completion loads it on first use.
_asb_names() {
    local f
    for f in ~/.local/share/agent-sandbox/*/config.json; do
        [ -f "$f" ] && basename "$(dirname "$f")"
    done
}
_asb_tools() {
    local here
    here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
    sed -n 's/^  "\([a-z0-9_-]*\)": {.*/\1/p' "$here/../tools.json" 2>/dev/null
}
_asb() {
    local cur=${COMP_WORDS[COMP_CWORD]} prev=${COMP_WORDS[COMP_CWORD-1]} cmd=${COMP_WORDS[1]}
    COMPREPLY=()
    if [ "$COMP_CWORD" -eq 1 ]; then
        COMPREPLY=($(compgen -W "new shell chrome ls start stop rebuild rm build help $(_asb_names)" -- "$cur"))
        return
    fi
    case $cmd in
        new)
            case $prev in
                --path|--readonly) compopt -o filenames 2>/dev/null; COMPREPLY=($(compgen -d -- "$cur")) ;;
                --tools) COMPREPLY=($(compgen -W "all none $(_asb_tools)" -- "$cur")) ;;
                --memory|--port) ;;
                --gpu) COMPREPLY=($(compgen -W "lease always --path --readonly --tools --chrome --port --memory" -- "$cur")) ;;
                *) [ "$COMP_CWORD" -gt 2 ] && COMPREPLY=($(compgen -W "--path --readonly --tools --chrome --gpu --port --memory" -- "$cur")) ;;
            esac ;;
        shell|chrome|rm|attach)
            if [ "$COMP_CWORD" -eq 2 ]; then
                COMPREPLY=($(compgen -W "$(_asb_names)" -- "$cur"))
            elif [ "$cmd" = chrome ]; then
                COMPREPLY=($(compgen -W "--print" -- "$cur"))
            elif [ "$cmd" = rm ]; then
                COMPREPLY=($(compgen -W "--purge --yes" -- "$cur"))
            fi ;;
        start|stop) COMPREPLY=($(compgen -W "--all $(_asb_names)" -- "$cur")) ;;
        rebuild)
            case $prev in
                --add-folder|--remove-folder|--add-readonly|--remove-readonly) compopt -o filenames 2>/dev/null; COMPREPLY=($(compgen -d -- "$cur")) ;;
                --tools) COMPREPLY=($(compgen -W "all none $(_asb_tools)" -- "$cur")) ;;
                --memory|--add-port|--remove-port) ;;
                --gpu) COMPREPLY=($(compgen -W "lease always --all --chrome --no-chrome --memory --tools --add-folder --remove-folder --add-readonly --remove-readonly --add-port --remove-port $(_asb_names)" -- "$cur")) ;;
                *) COMPREPLY=($(compgen -W "--all --chrome --no-chrome --gpu --no-gpu --memory --tools --add-folder --remove-folder --add-readonly --remove-readonly --add-port --remove-port $(_asb_names)" -- "$cur")) ;;
            esac ;;
        build) COMPREPLY=($(compgen -W "--pull" -- "$cur")) ;;
    esac
}
complete -F _asb asb
