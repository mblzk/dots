#!/bin/bash

# GLOBALS
g_BACKUPPATH="$HOME/.config_backed_up"

# USER-PROVIDED
u_NOINSTALL=false
u_NOBACKUP=false
u_DEBUG=false
u_DRYRUN=false

function print_help(){
        echo -e "\n---Dots setup---"
        echo -e "Sets up the dotfiles, configure them in config.json"
        echo -e "Arguments:"
        echo -e "-h/--help - this help"
        echo -e "-c/--collection <coll_name> - (required) what to set up"
        if command -v jq >/dev/null 2>&1 && [ -f "$PWD/config.json" ]; then
                while read -r coll; do
                        pkgs=$(jq -r ".collections.${coll}|join(\", \")" "$PWD/config.json")
                        echo -e "\t$coll - $pkgs"
                done < <(jq -r '.collections|keys[]' "$PWD/config.json")
        else
                echo -e "\t(run from the repo root with jq installed to list collections)"
        fi
        echo -e "-ni/--no-install - by default this tool tries to install the programs for which config is copied. This option disables that"
	    echo -e "-nb/--no-backup - by default this tool backups any previously present config to ~/.config_backed_up/ folder. This option disables that"
	    echo -e "-d/--debug - verbose output"
	    echo -e "--dry-run - print what would be done without changing anything"
}

function debug(){
        if [[ "$u_DEBUG" == true ]]; then
                echo -e "$1"
        fi
}

# Run a mutating command unless --dry-run; always describe it first.
function mutate(){
        local description="$1"
        shift
        if [[ "$u_DRYRUN" == true ]]; then
                echo "[dry-run] $description"
        else
                "$@"
        fi
}

function os_detect(){
        if [[ -f /etc/os-release ]]; then
                . /etc/os-release
                if [[ -n $ID_LIKE ]]; then
                        echo "$ID_LIKE"
                elif [[ -n $ID ]]; then
                        echo "$ID"
                else
                        echo "unknown"
                fi
        else
                echo "unknown"
        fi
}

function field_exists(){
# $1 is searched field, $2 is array of fields
        local search_field="$1"
        shift
        local array=("$@")
        for item in "${array[@]}"; do
                if [[ "$item" == "$search_field" ]]; then
                        return 0
                fi
        done
        return 1  
}

function dirmk(){
        if [ ! -d $1 ]; then
                echo "Folder $1 does not exist, creating"
                mkdir -p $1
        fi
}

#set -e
#set -u
trap 'echo "Something went horribly wrong on line $LINENO"; exit 1' ERR


# parse opts
while [[ "$#" -gt 0 ]]; do
	    case $1 in
	    -h|--help) print_help
		        exit 0
		        ;;
	    --collection=*) u_COLL="${1#*=}"
		        shift
		        ;;
        -c|--collection) u_COLL="$2"
		        shift
		        shift
		        ;;
	    -ni|--no-install) u_NOINSTALL=true
		        shift
		        ;;
	    -nb|--no-backup) u_NOBACKUP=true
		        shift
		        ;;
	    -d|--debug) u_DEBUG=true
		        shift
		        ;;
	    --dry-run) u_DRYRUN=true
		        shift
		        ;;
	    *) echo "Unknown parameter passed: $1"
		        print_help
		        exit 1
		        ;;
	esac
done

# check some prerequisites
if [ ! -f "$PWD/config.json" ] || [ ! -d "$PWD/configs" ]; then
        echo "Run this from the dotfiles repo root (config.json and configs/ not found in $PWD)" >&2
        exit 1
fi

# detect OS to decide installer
if [[ "$u_NOINSTALL" == "false" ]]; then 
        detected_os=$(os_detect)
        case "$detected_os" in
                debian)
                        echo "Debian detected, apt will be used"
                        [[ "$u_DRYRUN" == true ]] || sudo apt update
                        g_INSTALLER="sudo DEBIAN_FRONTEND=noninteractive apt install -y "
                        ;;
                arch)
                        echo "Arch detected, pacman will be used"
                        g_INSTALLER="sudo pacman -S --noconfirm "
                        ;;
                unknown)
                        echo "Couldn't identify OS. Only configs will be moved, handle installation yourself."
                        u_NOINSTALL=true
                        ;;
                *)
                        echo "Unsupported OS detected. Only configs will be moved, handle installation yourself."
                        u_NOINSTALL=true
                        ;;
        esac
fi

# check if jq is present
rc=0
command -v jq >/dev/null 2>&1 || rc=$? #hack to avoid triggering set -e (man set)
if [ "$rc" -ne 0 ]; then
    if [ "$u_DRYRUN" = true ]; then
        echo "jq is required to read config.json; install it first (dry-run makes no changes)" >&2
        exit 1
    fi
    if [ "$u_NOINSTALL" = true ]; then
        echo "No jq present and you refuse installs. Breaking" >&2
        exit 1
    fi
    echo "No jq present, you are going to need it anyway. Installing..."
    eval "${g_INSTALLER}jq"
fi


# parse packages in config
available_colls=($(jq -r '.collections|keys[]' config.json))
declare -A mapped_packages
for coll in "${available_colls[@]}"; do
        while read -r package; do
                mapped_packages[$coll]="${mapped_packages[$coll]} $package"
        done < <(jq -r ".collections.${coll}[]" config.json)
done

# check if selected collection is supported (present in config)
if [[ ! " ${!mapped_packages[@]} " =~ [[:space:]]${u_COLL}[[:space:]] ]]; then
        echo -e "No such collection!"
        print_help
        exit 1
fi

# prepare backup space
if [ "$u_NOBACKUP" = true ]; then
        echo -e "Running without backup, waiting 2s for your interrupt"
        sleep 2
else
        if [ -d "$g_BACKUPPATH" ]; then
                echo -e "Dropping old backup folder at $g_BACKUPPATH"
                mutate "rm -rf $g_BACKUPPATH" rm -rf "$g_BACKUPPATH"
        fi
        mutate "mkdir -p $g_BACKUPPATH" mkdir -p "$g_BACKUPPATH"
fi

declare -a faulty_packages
for desired_package in ${mapped_packages[$u_COLL]}; do
        declare -A pkg_info=()
        declare -a pkg_fields=()
        declare tmp_res
        
        # check whether the package is actually defined
        debug "Parsing pkg $desired_package"
        tmp_res=$(jq -r ".packages|has(\"$desired_package\")" config.json)
        if [ $tmp_res == "false" ]; then
                echo "Missing package $desired_package definition in config.json"
                faulty_packages+=($desired_package)
                continue
        fi

        # check whether the package definition contains any fields
        debug "Parsing fields of $desired_package"
        tmp_res=$(jq -r ".packages.$desired_package // empty" config.json)
        if [[ -z $tmp_res ]]; then
                echo "Missing fields in package $desired_package definition in config.json"
                faulty_packages+=($desired_package)
                continue
        fi

        # parse the package and get the field keys
        debug "Getting field keys of $desired_package"
        while read -r field; do
                pkg_fields+=($field)
        done < <(jq -r ".packages.${desired_package}|keys[]" config.json)

        # get field values
        for field in "${pkg_fields[@]}"; do
                while read -r val; do
                pkg_info[$field]="$val"
                done< <(jq -r ".packages.${desired_package}.${field}" config.json)
        done
        
        has_src=false
        has_tgt=false
        field_exists "confSrcPath" "${pkg_fields[@]}" && has_src=true
        field_exists "confTgtPath" "${pkg_fields[@]}" && has_tgt=true

        if [[ "$has_src" == true && "$has_tgt" == true ]]; then
                pkg_info[confTgtPath]=$(eval echo "${pkg_info[confTgtPath]}") #terrible hack to evaluate variables in config

                # backup old config (contents copied into a fresh backup dir, no nesting)
                if [ "$u_NOBACKUP" = false ] && [ -d "${pkg_info[confTgtPath]}" ]; then
                        backup_path="${g_BACKUPPATH}${pkg_info[confTgtPath]}"
                        echo -e "Backing up old config at ${backup_path}"
                        mutate "mkdir -p $(dirname "$backup_path")" mkdir -p "$(dirname "$backup_path")"
                        mutate "rm -rf $backup_path" rm -rf "$backup_path"
                        mutate "cp -Lr ${pkg_info[confTgtPath]} $backup_path" cp -Lr "${pkg_info[confTgtPath]}" "$backup_path"
                fi

                # ensure the parent exists, then clear the target so it can be relinked
                mutate "mkdir -p $(dirname "${pkg_info[confTgtPath]}")" mkdir -p "$(dirname "${pkg_info[confTgtPath]}")"
                mutate "rm -rf ${pkg_info[confTgtPath]}" rm -rf "${pkg_info[confTgtPath]}"
        elif [[ "$has_src" == false && "$has_tgt" == false ]]; then
                # install-only package: no config is linked
                if ! field_exists "pkgMgrName" "${pkg_fields[@]}"; then
                        echo "$desired_package has no confSrcPath/confTgtPath and no pkgMgrName"
                        faulty_packages+=("$desired_package")
                        continue
                fi
                if [ "$u_NOINSTALL" = false ]; then
                        debug "Running installation of $desired_package"
                        mutate "install ${pkg_info[pkgMgrName]}" bash -c "${g_INSTALLER}${pkg_info[pkgMgrName]}"
                else
                        debug "No installation needed for $desired_package"
                fi
                if field_exists "postMsg" "${pkg_fields[@]}"; then
                        echo -e "${pkg_info[postMsg]}"
                fi
                echo "Package ${desired_package} done!"
                continue
        else
                echo "$desired_package defines only one of confSrcPath/confTgtPath"
                faulty_packages+=("$desired_package")
                continue
        fi

        # install package (if needed)
        if [ "$u_NOINSTALL" = false ] && field_exists "pkgMgrName" "${pkg_fields[@]}";then
                debug "Running installation of $desired_package"
                mutate "install ${pkg_info[pkgMgrName]}" bash -c "${g_INSTALLER}${pkg_info[pkgMgrName]}"
        fi

        # remove colliding configs created by installers and link our config
        if [ -d "${pkg_info[confTgtPath]}" ]; then
                debug "Removing installer's default config for ${desired_package}"
                mutate "rm -rf ${pkg_info[confTgtPath]}" rm -rf "${pkg_info[confTgtPath]}"
        fi

        debug "Linking config for ${desired_package}"
        mutate "ln -s $PWD/${pkg_info[confSrcPath]} ${pkg_info[confTgtPath]}" ln -s "$PWD/${pkg_info[confSrcPath]}" "${pkg_info[confTgtPath]}"

        if field_exists "postMsg" "${pkg_fields[@]}"; then
                echo -e "${pkg_info[postMsg]}"
        fi

        echo "Package ${desired_package} done!"
done

echo -e "The following packages failed the installation: "
if [ "${#faulty_packages[@]}" -eq 0 ]; then
        echo -e "\tnone"
fi
for package in "${faulty_packages[@]}"; do
        echo -e "\t-$package"
done
