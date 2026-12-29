# What you read on a phone screen must be what runs. Besides NUL (refused in ask), the text may hold no control
# character other than newline and tab (a carriage return can hide a line), no invisible or direction-changing Unicode
# character (see text_problem), and no run of more than 5 blank lines
# (which would push a line off the screen). ask and run both check, since an entry file can be rewritten.
text_problem() {  # reads the text on stdin; prints the reason and returns 0 when there is a problem
  local t
  t=$(cat; printf x)
  if [ -n "$(printf '%s' "$t" | tr -cd '\001-\010\013-\037\177' | head -c 1)" ]; then echo "the command text has a control character other than newline and tab"; return 0; fi
  if hidden_chars "$t"; then echo "the command text has an invisible or direction-changing Unicode character"; return 0; fi
  return 1
}
blank_run_problem() {  # same, for runs of blank lines
  # U+FE0E and U+FE0F are allowed (hidden_chars) and draw as nothing alone, so they count as blank here
  LC_ALL=C awk 'BEGIN{n=0} {l=$0; gsub(/\357\270\216|\357\270\217/,"",l)} l ~ /^[ \t]*$/ {n++; if (n>5) bad=1; next} {n=0} END{exit bad?0:1}' && { echo "the command text has more than 5 blank lines in a row"; return 0; }
  return 1
}

gap_problem() {  # same, for a gap inside a line: it can push what follows out of a narrow view
  # a column count: a tab is 8, a space 1; U+FE0E and U+FE0F draw as nothing, so they neither count nor break a gap
  LC_ALL=C awk '{gsub(/\357\270\216|\357\270\217/,""); while (match($0,/[ \t]+/)) {r=substr($0,RSTART,RLENGTH); w=RLENGTH; w+=7*gsub(/\t/,"",r); if (w>40) bad=1; $0=substr($0,RSTART+RLENGTH)}} END{exit bad?0:1}' && { echo "the command text has a gap wider than 40 columns in a line (a tab counts as 8)"; return 0; }
  return 1
}

# The never-queue list: commands pocket will not run even on your Go. It is a backstop: a Makefile target, a script or an
# eval gets past any text filter, so the real guard is reading the text before Go. ask and run both check, run on the
# bytes it hashed, so an entry edited on disk is still refused. Quotes and backslashes are dropped first (so 'sudo' and
# \sudo are sudo), the text is cut into simple commands at | ; & ( ) { } ! ` $( and newlines, and each is split into words
# on whitespace, < and >.
# GLOBAL_DENY's first words (rm, sudo, mkfs, diskutil, dd, chmod) are among the words deny_problem checks from: a new
# entry with another first word needs that word added there too, which test-denylist.sh checks. A deny file's entries
# (cfg_deny) are added to the list, and their first words to the words checked.
# Each entry matches one simple command from its command word: no wildcard is an exact match, a trailing :* is a prefix,
# a trailing * is a glob.
GLOBAL_DENY=(
  'rm -rf /'
  'rm -rf / *'
  'rm -rf ~'
  'rm -rf ~/'
  'rm -rf $HOME'
  'rm -rf $HOME/'
  'sudo rm:*'
  'mkfs:*'
  'diskutil erase*'
  'diskutil zeroDisk*'
  'diskutil secureErase*'
  'dd if=:*'
  'chmod -R 777 /*'
)

# Commands that stop for a password typed at a terminal, which a tap cannot give: security unlock-keychain, passwd, su,
# and ssh-add loading keys with no key file (-d, -l, -L and -D ask nothing; -K can still ask for a PIN).
# Lock and unlock flags (-x and -X, including clusters) are refused even with a key file. A password given with -p
# would be stored with the queued text, so that is refused too. Every word is checked, so a wrapper does not hide one.
PROMPT_REASON="needs a password typed at a terminal"

deny_prompt() {  # words from one that could be such a command; prints the reason and returns 0 when refused
  local cmd=${1##*/} a flags actions=''
  shift
  case $cmd in
    passwd|su) echo "$PROMPT_REASON"; return 0 ;;
    security)
      while [ $# -gt 0 ]; do
        case $1 in -p) shift; [ $# -gt 0 ] && shift ;; -*) shift ;; *) break ;; esac
      done
      [ "${1:-}" = unlock-keychain ] || return 1
      shift
      for a in "$@"; do
        case $a in -p*) echo "holds a password on the command line"; return 0 ;; esac
      done
      echo "$PROMPT_REASON"; return 0 ;;
    ssh-add)
      while [ $# -gt 0 ]; do
        case $1 in
          --) shift; break ;;
          --*) shift ;;
          -?*) flags=${1%%[tEShHes]*}   # a letter that takes a value ends the flags
               [[ $flags == *[xX]* ]] && { echo "$PROMPT_REASON"; return 0; }
               actions+=$flags   # scan later flag words for locks before allowing an action
               a=${1#"$flags"}
               shift
               [ ${#a} -eq 1 ] && [ $# -gt 0 ] && shift ;;
          *) break ;;
        esac
      done
      [ $# -gt 0 ] && return 1
      [[ $actions == *[lLD]* || ( $actions == *d* && $actions != *K* ) ]] && return 1
      echo "$PROMPT_REASON"; return 0 ;;
  esac
  return 1
}

deny_global() {  # a simple command's words from its command word; prints the pattern it hits
  local c=$1 p
  for p in "${GLOBAL_DENY[@]}" ${cfg_deny[@]+"${cfg_deny[@]}"}; do
    case $p in
      *':*') [[ $c == "${p%:\*}" || $c == "${p%:\*}"* ]] && { echo "$p"; return 0; } ;;
      *'*') [[ $c == "${p%\*}"* ]] && { echo "$p"; return 0; } ;;
      *) [[ $c == "$p" ]] && { echo "$p"; return 0; } ;;
    esac
  done
  return 1
}

# A glob counts as leaving: bash before 5.2 (a Mac's /bin/bash is 3.2) expands .? and .* to .., and a * or [ can match
# a name the text does not show.
# debt: the text is judged by where it leads (resolve_path), but a link can still change between the tap's check and the run. The
# ceiling is that only the user's own sessions write in scratch; the upgrade path is running rm with the resolved path.
resolve_path() {  # an absolute path; prints where it leads: the whole path when it exists, else its deepest existing ancestor with the rest appended
  local p=$1 rest='' base
  command -v realpath >/dev/null 2>&1 || return 1   # no way to tell where a path leads: the caller counts it as outside
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p=${p%/}; done
  while [ ! -e "$p" ] && [ ! -L "$p" ]; do
    rest=/${p##*/}$rest
    p=${p%/*}
    [ -n "$p" ] || return 1
  done
  base=$(realpath "$p" 2>/dev/null) && [ -n "$base" ] || return 1
  printf '%s%s\n' "$base" "$rest"
}

# A final component that is itself a link leading outside is refused too, though rm would remove only the link: the safe side, kept simple.
in_scratch() {  # a path the recursive rm names: under the scratchpad, with no .., no glob and nothing left to expand, and leading nowhere else
  local p=$1 s r rs
  s=   # an empty prefix list never runs the loop below; under set -u an unset s would abort and the deny would read that as no match
  case $p in *'$'*|*'..'/*|*/'..'|'..'|*[\*\?\[]*) return 1 ;; esac
  for s in $SCRATCH_PREFIXES; do [[ $p == "$s"?* ]] && break; s=; done
  [ -n "$s" ] || return 1
  r=$(resolve_path "$p") || return 1
  # each prefix is resolved the same way (a Mac's /tmp is a link to /private/tmp); one that does not exist matches nothing
  for s in $SCRATCH_PREFIXES; do
    [ -d "$s" ] || continue
    rs=$(resolve_path "$s") || continue
    [[ $r == "$rs"/?* ]] && return 0
  done
  return 1
}

# git push's long options (git 2.55's `git push --git-completion-helper`, plus the hidden thin, branches and tags). git takes
# any unambiguous prefix of a long option, so --del is --delete and --pru is --prune.
PUSH_LONGOPTS=(verbose quiet repo all branches mirror delete tags dry-run porcelain force force-with-lease force-if-includes
  recurse-submodules receive-pack exec set-upstream progress prune no-verify follow-tags signed atomic push-option ipv4 ipv6
  verify thin no-thin)

long_push_opt() {  # a long option's name (no dashes, no =value); prints what it can mean: the exact option, else each one it abbreviates
  local n=$1 o hits=
  for o in "${PUSH_LONGOPTS[@]}"; do
    [ "$o" = "$n" ] && { echo "$o"; return; }
    [[ $o == "$n"* ]] && hits="$hits $o"
  done
  echo $hits   # an ambiguous prefix makes git refuse the command, so reading it as every option it could be only refuses more
}

covers_main() {  # a refspec destination; returns 0 when it is main or master, or a pattern that matches them
  local d=${1#+} n
  case $d in
    main|master|refs/heads/main|refs/heads/master) return 0 ;;
    *[\*\?\[]*) for n in main master refs/heads/main refs/heads/master; do [[ $n == $d ]] && return 0; done ;;
  esac
  return 1
}

# deny_push: the words after "git push". Prints the reason and returns 0 when refused. A plain push naming main or master
# goes to your Go: a branch rule on the server (no deletion, no non-fast-forward) is what stops a bad one. Refused are a
# force push, and a delete of main or master: --delete or a short flag holding d with a main/master name or a pattern that
# covers it, an empty-source refspec (:main), and --prune with --all, --branches or a refspec that covers main or master
# (--prune deletes the remote's branches that have no local one, main included). A --prune with no refspec of its own, or
# with the matching refspec ":", is refused too: git then takes the configured one. -o takes a value, which may be
# attached (-odeploy), so a short flag's letters end at its o. The remote (the first word that is not an
# option) is not a branch, so a remote named main is fine.
deny_push() {
  local a n o cands hasv flags endopts=no skip=no del=no prune=no all=no repo=no implicit=yes
  local -a pos=() refs=()
  for a in "$@"; do
    if [ $endopts = yes ]; then case $a in +*) echo "force push"; return 0 ;; esac; continue; fi
    case $a in
      --) endopts=yes ;;
      --*) n=${a#--}; n=${n%%=*}
           for o in $(long_push_opt "$n"); do
             case $o in force|force-with-lease|force-if-includes|mirror) echo "force push"; return 0 ;; esac
           done ;;
      -*) [[ ${a%%o*} == *f* ]] && { echo "force push"; return 0; } ;;
      +*) echo "force push"; return 0 ;;
    esac
  done
  endopts=no
  for a in "$@"; do
    if [ $skip = yes ]; then skip=no; continue; fi
    if [ $endopts = yes ]; then pos+=("$a"); continue; fi
    case $a in
      --) endopts=yes ;;
      --*) n=${a#--}; hasv=no; [[ $n == *=* ]] && hasv=yes; n=${n%%=*}; cands=$(long_push_opt "$n")
           for o in $cands; do
             case $o in
               delete) del=yes ;;
               prune) prune=yes ;;
               all|branches) all=yes ;;
               repo) repo=yes; [ $hasv = no ] && [ "$cands" = repo ] && skip=yes ;;
               receive-pack|exec|push-option|recurse-submodules) [ $hasv = no ] && [ "$cands" = "$o" ] && skip=yes ;;
             esac
           done ;;
      -*) flags=${a%%o*}
          [[ $flags == *d* ]] && del=yes
          [ "$a" = "${flags}o" ] && skip=yes ;;   # a cluster ending in o takes the next word as its value
      *) pos+=("$a") ;;
    esac
  done
  if [ $repo = yes ]; then refs=(${pos[@]+"${pos[@]}"}); else refs=(${pos[@]+"${pos[@]:1}"}); fi
  [ $prune = yes ] && [ $all = yes ] && { echo "delete of main"; return 0; }
  if [ $prune = yes ]; then
    for a in ${refs[@]+"${refs[@]}"}; do
      # a comment's words are not refspecs, and a word holding $ may expand to nothing
      case $a in '#'*) break ;; :|*'$'*) ;; *) implicit=no ;; esac
    done
    [ $implicit = yes ] && { echo "delete of main"; return 0; }
  fi
  for a in ${refs[@]+"${refs[@]}"}; do
    a=${a#+}
    if [[ $a == :* ]]; then covers_main "${a#:}" && { echo "delete of main"; return 0; }; continue; fi
    if [ $del = yes ] || [ $prune = yes ]; then covers_main "${a#*:}" && { echo "delete of main"; return 0; }; fi
  done
  return 1
}

# A git config key set for one command can turn a push into a forced one, or any word into push: an alias, a remote's
# push refspec (+ forces) or its mirror mode. Such a key given with -c, --config-env, git config or GIT_CONFIG_KEY_<n>
# is refused, whatever its value; GIT_CONFIG_PARAMETERS is refused whole. Keys are compared in lower case, as git does.
# debt: config that names a file (include.path, includeIf.*.path, GIT_CONFIG_GLOBAL, GIT_CONFIG_SYSTEM) can carry the same keys and is
# not read; every git config word that looks like such a key is refused, a value or a --file path included. Upgrade: parse git config's arguments.
GIT_CONFIG_REASON="git alias or push config"
git_config_key() {  # a key, or key=value; 0 when it is one of those
  local k
  k=$(printf '%s' "${1%%=*}" | tr '[:upper:]' '[:lower:]')
  case $k in alias.*|remote.*.push|remote.*.mirror) return 0 ;; esac
  return 1
}

deny_command() {  # words of one simple command (from its command word, folded); prints the reason and returns 0 when refused
  local cmd=${1##*/} a hit recursive=no ends=no renames=no npaths=0 outside=no
  shift
  hit=$(deny_global "$cmd${*:+ $*}") && { echo "global deny list: $hit"; return 0; }
  case $cmd in
    git)  # skip git's global options to reach the subcommand, reading each -c and --config-env key on the way
      while [ $# -gt 0 ]; do
        case $1 in
          -c|--config-env) shift; [ $# -gt 0 ] || break; git_config_key "$1" && { echo "$GIT_CONFIG_REASON"; return 0; }; shift ;;
          --config-env=*) git_config_key "${1#*=}" && { echo "$GIT_CONFIG_REASON"; return 0; }; shift ;;
          -C|--git-dir|--work-tree|--namespace|--exec-path) shift; [ $# -gt 0 ] && shift ;;
          -*) shift ;;
          *) break ;;
        esac
      done
      case ${1:-} in
        push|send-pack) ;;   # send-pack is push's plumbing: --force, --mirror and +refspecs force the same way
        config) shift
                for a in "$@"; do
                  case $a in -*) ;; *) git_config_key "$a" && { echo "$GIT_CONFIG_REASON"; return 0; } ;; esac
                done
                # renaming a section to alias or remote.<name> makes its keys alias.* or remote.*.push; git takes any
                # prefix of --rename-section from --ren on (--rem is --remove-section), the subcommand spelling in full only
                renames=no
                for a in "$@"; do
                  case $a in rename-section) renames=yes ;; --ren*) [[ --rename-section == "$a"* ]] && renames=yes ;; esac
                done
                if [ $renames = yes ]; then
                  for a in "$@"; do
                    a=$(printf '%s' "$a" | tr '[:upper:]' '[:lower:]')
                    case $a in alias|remote|remote.*) echo "$GIT_CONFIG_REASON"; return 0 ;; esac
                  done
                fi
                return 1 ;;
        *) return 1 ;;
      esac
      shift
      hit=$(deny_push "$@") && { echo "$hit"; return 0; } ;;
    rm)
      for a in "$@"; do
        if [ $ends = no ] && [ "$a" = -- ]; then ends=yes; continue; fi
        if [ $ends = no ]; then
          # GNU rm takes any unambiguous prefix of a long option, and --r is already only --recursive
          case $a in --r*) [[ recursive == "${a#--}"* ]] && recursive=yes; continue ;; --*) continue ;; -*[rR]*) recursive=yes; continue ;; -?*) continue ;; esac
        fi
        npaths=$((npaths + 1))
        in_scratch "$a" || outside=yes
      done
      if [ $recursive = yes ] && { [ $npaths -eq 0 ] || [ $outside = yes ]; }; then echo "recursive rm outside scratch"; return 0; fi ;;
  esac
  return 1
}

# Bash expands a word like {main,topic} into main and topic before git sees it, but the cut at { and } below would split it
# apart, so --delete origin {main,topic} would no longer show main next to --delete. Each word with a comma group is
# replaced by its expansions here, first. The same expansion applies to a word inside quotes (they are dropped by then),
# which can only refuse more. A word over BRACE_CUTOFF is left as it is (see long_brace_word).
BRACE_CUTOFF=300   # a longer word is not expanded; in a push it refuses the text (deny_problem)

long_brace_word() {  # text; 0 when a word over the cutoff holds a {a,b} group
  local line word
  local -a words
  while IFS= read -r line || [ -n "$line" ]; do
    read -ra words <<< "$line"
    for word in ${words[@]+"${words[@]}"}; do
      [[ ${#word} -gt $BRACE_CUTOFF && $word == *\{*,*\}* ]] && return 0
    done
  done <<< "$1"
  return 1
}

# A redirection and its target are not arguments: "git push --prune origin 2>&1" names no refspec.
drop_redirects() {  # text with its quotes still in, so a quoted target goes whole; prints it without them
  local word='("[^"]*"|'\''[^'\'']*'\''|[^[:blank:]|;&()<>"'\''])+'
  printf '%s\n' "$1" | sed -E "s/((^|[[:blank:]])[0-9]+|&)?(>>|>\\||<<<|<<|<>|>|<)&?[[:blank:]]*$word/ /g"
}

expand_word() {  # one word; prints each brace expansion of it on its own line (a word without a comma group prints itself)
  local w=$1 re='^(.*)\{([^{}]*,[^{}]*)\}(.*)$' p pre post nl list
  local -a alts
  if [ "${#w}" -gt "$BRACE_CUTOFF" ]; then echo "$w"; return; fi
  if [[ $w =~ $re ]]; then
    pre=${BASH_REMATCH[1]} post=${BASH_REMATCH[3]}   # the recursive call below overwrites BASH_REMATCH
    # no mapfile: a Mac's own bash is 3.2, and a forced command may land on it
    nl=$'\n' list=${BASH_REMATCH[2]//,/$nl} alts=()
    while IFS= read -r p; do alts+=("$p"); done <<< "$list"
    for p in "${alts[@]}"; do expand_word "$pre$p$post"; done
  else
    echo "$w"
  fi
}

expand_braces() {  # text; prints it with every word that holds a {a,b} group replaced by its expansions
  local line word out ex
  local -a words
  while IFS= read -r line || [ -n "$line" ]; do
    out=
    read -ra words <<< "$line"
    for word in ${words[@]+"${words[@]}"}; do
      if [[ $word == *\{*,*\}* ]]; then ex=$(expand_word "$word"); out="$out ${ex//$'\n'/ }"; else out="$out $word"; fi
    done
    printf '%s\n' "$out"
  done <<< "$1"
}

deny_file_word() {  # a command word; 0 when a deny file entry's first word starts it
  local p first
  for p in ${cfg_deny[@]+"${cfg_deny[@]}"}; do
    first=${p%%[[:blank:]]*}; first=${first%:\*}; first=${first%\*}
    [[ $1 == "$first"* ]] && return 0
  done
  return 1
}

# A line ending in an odd number of backslashes goes on to the next: bash drops that backslash and the line break. Without
# this the checks, which drop backslashes, would read the two halves as two commands.
# bash does not continue a comment or a quoted heredoc's lines, its end line included (<<'E\' ends at a line E\), so
# joining one would glue the next command's first word to it and hide it. Neither is worked out: the lines are always
# checked both ways, which can only refuse more.
# debt: each line is also judged alone, so a command that is only refused without its continued lines is refused: a prune
# push whose branch is on the next line, or rm -r or ssh-add with their argument there
join_lines() {  # text; prints it with its continued lines joined
  local line tail
  while IFS= read -r line || [ -n "$line" ]; do
    tail=${line##*[!\\]}
    if [ $((${#tail} % 2)) -eq 1 ]; then printf '%s' "${line%\\}"; else printf '%s\n' "$line"; fi
  done <<< "$1"
}

# The line after one that bash does not continue starts a command of its own, which may be continued itself; the two
# readings above glue its first word on or split it. So each later line of a continued run is also joined from there on.
# debt: quadratic in the length of a run: 500 lines of "a \", about the most that fits, take 13 s, and 200 lines of
# "git \" under a comment take over 50 s, as each checked word starts a subshell; bound the run if a real command gets long
join_tails() {  # text; prints every continued run again from its second line, from its third, and so on
  local line tail part i
  local -a run=()
  while IFS= read -r line || [ -n "$line" ]; do
    tail=${line##*[!\\]}
    if [ $((${#tail} % 2)) -eq 1 ]; then run+=("${line%\\}"); continue; fi
    run+=("$line"); part=
    for ((i = ${#run[@]} - 1; i > 0; i--)); do part=${run[i]}$part; printf '%s\n' "$part"; done
    run=()
  done <<< "$1"
  part=
  for ((i = ${#run[@]} - 1; i > 0; i--)); do part=${run[i]}$part; printf '%s\n' "$part"; done
}

deny_problem() {  # reads the text on stdin; prints the reason and returns 0 when it is on the never-queue list
  local t s low bare whole c seg lseg i j n reason='' reason2 home_re
  local git_re='(^|[^A-Za-z0-9_.-])git([^A-Za-z0-9_.-]|$)' push_re='(^|[^A-Za-z0-9_.-])push([^A-Za-z0-9_.-]|$)'
  local -a w lw
  whole=$(cat; printf x); whole=${whole%x}
  t=$(join_lines "$whole")   # first, so every check below sees the lines bash would run
  t=$t$'\n'$whole
  # bash does not continue a comment or a quoted heredoc's line; a text with neither mark skips the extra reading
  [[ $whole != *'#'* && $t != *'<<'* ]] || t=$t$'\n'$(join_tails "$whole")
  s=$t
  for c in "'" '"' '\'; do s=${s//"$c"/}; done
  home_re=$(printf '%s' "$HOME" | sed 's/[][\\.^$*+?(){}|]/\\&/g')   # every character a pattern would read as its own
  # .claude and the other files below as path components: a run starts in the home folder, so a relative name, ./name or
  # x/../name is the home folder's too, and so is ~+/name or ~<user>/name. A project's own file of the name is refused with it.
  # .profile is also an everyday jq filter, so a bare one counts only in the text as written, quotes kept.
  # debt: matches the spelling, not the file: a glob (.cl*), a brace word, $PWD/name, a command substitution or ${HOME:-}
  # before it, /proc/self/cwd, .CLAUDE (a case-blind disk) and a bare quoted '.profile' still name it; the upgrade is to
  # resolve the word.
  local word="(^|[[:space:];&|(){}=:<>,\`!]" folder="/\\.\\./+|~[A-Za-z0-9._+-]*/+|\\\$HOME/+|\\\$\\{HOME\\}/+|$home_re/+"
  local tilde=\~ end='([^A-Za-z0-9._-]|$)' sep='/+(\./+)*' dots='(\.\.?/+)*' names name re
  local path="$word|$folder)$dots"
  names="\\.claude|\\.config${sep}pocket|\\.ssh${sep}(authorized_keys2?|rc|environment|config)"
  names+="|\\.(zshenv|zprofile|zshrc|zlogin|zlogout|bashrc|bash_profile|bash_login|bash_logout)"
  for re in "$path(\\.claude\\.json)([^A-Za-z0-9_-]|\$)" "$path($names)$end"; do
    if [[ $t =~ $re || $s =~ $re ]]; then
      name=${BASH_REMATCH[3]}
      case $name in .config*) name=.config/pocket ;; .ssh*) name=.ssh/${name##*/} ;; esac
      echo "$tilde/$name"; return 0
    fi
  done
  re="(($folder)$dots|$word)(\\.\\.?/+)+)\\.profile$end"   # with a folder before it
  name="$word)\\.profile$end"   # bare, so only with its quotes kept; backslashes are dropped as everywhere
  if [[ $t =~ $re || $s =~ $re || ${t//\\/} =~ $name ]]; then echo "$tilde/.profile"; return 0; fi
  low=$(printf '%sx' "$s" | fold_case) || { echo "cannot normalize command words"; return 0; }
  if [[ ${low%x} =~ $git_re && $s =~ $push_re ]] && long_brace_word "$s"; then
    echo "brace word over $BRACE_CUTOFF characters in a push: too long to check"; return 0
  fi
  # checked as written and again without redirections, so the second reading can only refuse more
  bare=$(drop_redirects "$t")
  for c in "'" '"' \\; do bare=${bare//"$c"/}; done
  s=$(expand_braces "$s"$'\n'"$bare")
  s=${s//'$('/$'\n'}
  for c in '|' ';' '&' '(' ')' '{' '}' '`' '!'; do s=${s//"$c"/$'\n'}; done
  for c in '<' '>'; do s=${s//"$c"/ }; done
  low=$(printf '%sx' "$s" | fold_case) || { echo "cannot normalize command words"; return 0; }
  low=${low%x}   # the same lines and words, folded: lw[j] is w[j] as the disk reads it
  while IFS= read -r seg && IFS= read -r lseg <&3; do
    read -ra w <<< "$seg"
    read -ra lw <<< "$lseg"
    n=${#w[@]}
    for ((i = 0; i < n; i++)); do
      case ${lw[i]} in op|/*/op) echo "needs the Mac"; return 0 ;; sudo|/*/sudo) reason=sudo ;; esac
    done
    # Every word that could start a refused command is checked as one, not only the command word, so no wrapper
    # (timeout 5, nice -n 10, env -u X, xargs -n 1, find -exec, one not listed here) hides it. A word that only
    # names one (echo rm -rf x) is refused too: that costs you a terminal, like op.
    for ((j = 0; j < n; j++)); do
      case ${w[j]} in   # git config from the environment, in any word: an assignment can stand before git or be exported
        GIT_CONFIG_PARAMETERS=*) echo "$GIT_CONFIG_REASON"; return 0 ;;
        GIT_CONFIG_KEY_*=*) git_config_key "${w[j]#*=}" && { echo "$GIT_CONFIG_REASON"; return 0; } ;;
      esac
      case ${lw[j]} in   # by the whole word or a bin/ path: /etc/passwd is a file, not the command
        security|passwd|su|ssh-add|*/bin/security|*/bin/passwd|*/bin/su|*/bin/ssh-add)
          [ "$reason" = sudo ] || { reason2=$(deny_prompt "${lw[j]}" "${w[@]:j+1}") && { echo "$reason2"; return 0; }; } ;;
      esac
      case ${lw[j]##*/} in
        rm*|git|sudo|mkfs*|diskutil*|dd*|chmod*) ;;
        *) deny_file_word "${lw[j]##*/}" || continue ;;
      esac
      reason2=$(deny_command "${lw[j]}" "${w[@]:j+1}") && { echo "$reason2"; return 0; }
    done
    [ "$reason" = sudo ] && { echo sudo; return 0; }
  done 3<<< "$low" <<< "$s"
  return 1
}

