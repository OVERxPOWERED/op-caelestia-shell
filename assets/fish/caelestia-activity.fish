# Lets the Caelestia bar show terminal commands that take a while.
# Installed to ~/.config/fish/conf.d; delete it there to turn this off.
# It records only the program's name (never its arguments), as an empty file in the runtime folder.

status is-interactive; and set -q XDG_RUNTIME_DIR; or exit

function __caelestia_activity_start --on-event fish_preexec
    set -g __caelestia_activity
    set -l dir $XDG_RUNTIME_DIR/caelestia-activity
    test -d $dir; or return

    # "cd project && make" is about make: take the first program that can take a while
    set -l name
    for part in (string split -n \n -- (string replace -ra '&&|\|\|?|;|&' \n -- $argv[1]))
        set -l words (string split -n ' ' -- $part)
        while set -q words[1]; and string match -qr '^(sudo|doas|env|time|command|builtin|nohup|nice|and|or|not|-.*|\w+=.*)$' -- $words[1]
            set -e words[1]
        end
        set -q words[1]; or continue
        set name (string replace -ra '[^\w+-]' '' -- (path basename -- $words[1]))
        test -n "$name"; or continue
        contains -- $name cd pushd popd z set export echo printf test source mkdir clear true false; and continue
        break
    end
    test -n "$name"; or return

    # Programs you sit in rather than wait for. The shell also notices the ones that take over the terminal
    contains -- $name vi vim nvim nano hx emacs micro less more man info ssh mosh tmux zellij screen fish bash zsh sh python python3 ipython node claude codex agy htop btop top watch tail journalctl fzf yazi ranger nnn lazygit tig gdb psql sqlite3 mysql mpv cava foot kitty; and return

    set -g __caelestia_activity $dir/$fish_pid.(date +%s).$name
    echo -n >$__caelestia_activity
end

function __caelestia_activity_end --on-event fish_postexec
    set -l code $status
    set -l took $CMD_DURATION
    test -n "$__caelestia_activity"; or return
    # Quick commands and ones you stopped with Ctrl+C need no announcement
    if test $took -lt 10000 -o $code -eq 130
        command rm -f -- $__caelestia_activity
    else if test -e $__caelestia_activity
        command mv -- $__caelestia_activity $__caelestia_activity.done.$code
    end
    set -g __caelestia_activity
end
