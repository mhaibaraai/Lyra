#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
    cat <<'EOF'
用法：bash scripts/release.sh [patch|minor|major|current|X.Y.Z] [选项]

选项：
  --dry-run   演练模式：执行全部检查、更新日志预览与本地打包，不修改提交历史也不推送
  --yes, -y   跳过交互确认，直接执行发布
  --help, -h  显示帮助

示例：
  bash scripts/release.sh
  bash scripts/release.sh patch
  bash scripts/release.sh 0.1.0 --dry-run
EOF
}

bump_arg=""
dry_run=false
auto_yes=false

for arg in "$@"; do
    case "$arg" in
        --dry-run) dry_run=true ;;
        --yes|-y) auto_yes=true ;;
        --help|-h) usage; exit 0 ;;
        -*)
            echo "未知选项：$arg" >&2
            usage >&2
            exit 2
            ;;
        *)
            if [[ -n "$bump_arg" ]]; then
                echo "只能指定一个版本参数：$arg" >&2
                exit 2
            fi
            bump_arg="$arg"
            ;;
    esac
done

if ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo "当前目录不是 Git 仓库。" >&2
    exit 1
fi

if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
    echo "仓库还没有任何提交，请先完成首次提交。" >&2
    exit 1
fi

branch="$(git branch --show-current)"
if [[ "$branch" != "main" ]]; then
    if [[ "$dry_run" == true ]]; then
        echo "提示：当前分支为 $branch（正式发版需在 main 分支执行）。" >&2
    else
        echo "请在 main 分支执行发版，当前分支为：$branch" >&2
        exit 1
    fi
fi

if [[ -n "$(git status --porcelain)" ]]; then
    echo "工作区存在未提交改动，请先提交或暂存后再发版。" >&2
    exit 1
fi

has_origin=false
if git remote get-url origin >/dev/null 2>&1; then
    has_origin=true
    if [[ "$dry_run" == false ]]; then
        git fetch origin --tags --quiet
        if git rev-parse --verify origin/main >/dev/null 2>&1; then
            behind="$(git rev-list --count HEAD..origin/main)"
            if [[ "$behind" -gt 0 ]]; then
                echo "本地 main 落后 origin/main ${behind} 个提交，请先拉取更新。" >&2
                exit 1
            fi
        fi
    fi
elif [[ "$dry_run" == false ]]; then
    echo "未配置 origin 远程仓库，无法推送发版。" >&2
    exit 1
fi

current_version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
current_build="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
if [[ ! "$current_version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "Info.plist 中的版本号格式无效：$current_version" >&2
    exit 2
fi
if [[ ! "$current_build" =~ ^[1-9][0-9]*$ ]]; then
    echo "Info.plist 中的构建号必须是正整数：$current_build" >&2
    exit 2
fi

IFS='.' read -r cur_major cur_minor cur_patch <<< "$current_version"
next_patch="${cur_major}.${cur_minor}.$((cur_patch + 1))"
next_minor="${cur_major}.$((cur_minor + 1)).0"
next_major="$((cur_major + 1)).0.0"

last_tag="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"

resolve_version() {
    local target="$1"
    case "$target" in
        current) echo "$current_version" ;;
        patch) echo "$next_patch" ;;
        minor) echo "$next_minor" ;;
        major) echo "$next_major" ;;
        *)
            if [[ "$target" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
                echo "$target"
            else
                echo "无效的版本参数：$target（可选 patch、minor、major、current 或 X.Y.Z）" >&2
                exit 2
            fi
            ;;
    esac
}

if [[ -z "$bump_arg" ]]; then
    if [[ ! -t 0 ]]; then
        echo "非交互终端请显式传入版本参数（例如 patch / minor / major / current / X.Y.Z）。" >&2
        exit 2
    fi
    echo "当前版本：v${current_version}（构建号 ${current_build}），最近标签：${last_tag:-无}"
    if [[ -z "$last_tag" ]]; then
        echo "  1) current -> v${current_version}（首次发版推荐）"
        echo "  2) patch   -> v${next_patch}"
        echo "  3) minor   -> v${next_minor}"
        echo "  4) major   -> v${next_major}"
        echo "  5) 自定义版本号"
        read -r -p "请选择目标版本 [1]: " choice
        choice="${choice:-1}"
        case "$choice" in
            1) next_version="$current_version" ;;
            2) next_version="$next_patch" ;;
            3) next_version="$next_minor" ;;
            4) next_version="$next_major" ;;
            5)
                read -r -p "请输入版本号（例如 0.2.0）: " custom_ver
                next_version="$(resolve_version "$custom_ver")"
                ;;
            *) echo "无效选项：$choice" >&2; exit 2 ;;
        esac
    else
        echo "  1) patch   -> v${next_patch}"
        echo "  2) minor   -> v${next_minor}"
        echo "  3) major   -> v${next_major}"
        echo "  4) 自定义版本号"
        read -r -p "请选择目标版本 [1]: " choice
        choice="${choice:-1}"
        case "$choice" in
            1) next_version="$next_patch" ;;
            2) next_version="$next_minor" ;;
            3) next_version="$next_major" ;;
            4)
                read -r -p "请输入版本号（例如 0.2.0）: " custom_ver
                next_version="$(resolve_version "$custom_ver")"
                ;;
            *) echo "无效选项：$choice" >&2; exit 2 ;;
        esac
    fi
else
    next_version="$(resolve_version "$bump_arg")"
fi

tag="v${next_version}"
if git rev-parse --verify "refs/tags/${tag}" >/dev/null 2>&1; then
    echo "标签 ${tag} 已存在，请使用新的版本号。" >&2
    exit 1
fi

if [[ "$next_version" == "$current_version" && -z "$last_tag" ]]; then
    next_build="$current_build"
else
    next_build="$((current_build + 1))"
fi

generate_release_notes() {
    local range=""
    if [[ -n "$last_tag" ]]; then
        range="${last_tag}..HEAD"
    fi

    local feats=() fixes=() perfs=() refactors=() docs=() others=()
    local line subject short_hash clean

    while IFS=$'\t' read -r short_hash subject || [[ -n "${short_hash:-}" ]]; do
        [[ -z "$subject" ]] && continue
        if [[ "$subject" =~ ^chore\(release\): ]]; then
            continue
        fi
        case "$subject" in
            feat:*|feat\(*\):*)
                clean="${subject#*: }"
                feats+=("- ${clean} (${short_hash})")
                ;;
            fix:*|fix\(*\):*)
                clean="${subject#*: }"
                fixes+=("- ${clean} (${short_hash})")
                ;;
            perf:*|perf\(*\):*)
                clean="${subject#*: }"
                perfs+=("- ${clean} (${short_hash})")
                ;;
            refactor:*|refactor\(*\):*)
                clean="${subject#*: }"
                refactors+=("- ${clean} (${short_hash})")
                ;;
            docs:*|docs\(*\):*)
                clean="${subject#*: }"
                docs+=("- ${clean} (${short_hash})")
                ;;
            *)
                others+=("- ${subject} (${short_hash})")
                ;;
        esac
    done < <(git log ${range:+"$range"} --no-merges --pretty=tformat:'%h%x09%s')

    local printed=false
    print_group() {
        local heading="$1"
        shift
        if [[ $# -gt 0 ]]; then
            if [[ "$printed" == true ]]; then
                echo ""
            fi
            echo "### ${heading}"
            echo ""
            printf '%s\n' "$@"
            printed=true
        fi
    }

    print_group "新增" "${feats[@]+"${feats[@]}"}"
    print_group "修复" "${fixes[@]+"${fixes[@]}"}"
    print_group "性能" "${perfs[@]+"${perfs[@]}"}"
    print_group "重构" "${refactors[@]+"${refactors[@]}"}"
    print_group "文档" "${docs[@]+"${docs[@]}"}"
    print_group "其他" "${others[@]+"${others[@]}"}"

    if [[ "$printed" == false ]]; then
        echo "- 维护性发布"
    fi
}

release_date="$(date +%Y-%m-%d)"
notes_body="$(generate_release_notes)"

echo ""
echo "================ 发版摘要 ================"
echo "目标版本：${tag}（构建号 ${current_build} -> ${next_build}）"
echo "发布日期：${release_date}"
echo "模式：$([[ "$dry_run" == true ]] && echo "演练（--dry-run）" || echo "正式发版")"
echo ""
echo "本次更新日志预览："
echo "${notes_body}"
echo "=========================================="
echo ""

if [[ "$dry_run" == false && "$auto_yes" == false ]]; then
    read -r -p "确认已通过本地检查并继续发版 ${tag}？[y/N] " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo "已取消发版。"
        exit 0
    fi
fi

had_changelog=false
[[ -f CHANGELOG.md ]] && had_changelog=true

restore_on_dry_run() {
    if [[ "$dry_run" == true ]]; then
        git checkout -- Resources/Info.plist 2>/dev/null || true
        if [[ "$had_changelog" == true ]]; then
            git checkout -- CHANGELOG.md 2>/dev/null || true
        else
            rm -f CHANGELOG.md
        fi
    fi
}
trap restore_on_dry_run EXIT

plutil -replace CFBundleShortVersionString -string "$next_version" Resources/Info.plist
plutil -replace CFBundleVersion -string "$next_build" Resources/Info.plist

tmp_changelog="$(mktemp)"
{
    echo "# 更新日志"
    echo ""
    echo "## [${tag}] - ${release_date}"
    echo ""
    echo "${notes_body}"
    if [[ -f CHANGELOG.md ]]; then
        echo ""
        awk 'NR == 1 && /^# / { next } NR == 2 && /^$/ { next } { print }' CHANGELOG.md
    fi
} > "$tmp_changelog"
mv "$tmp_changelog" CHANGELOG.md

echo "-> 校验 Swift 格式、脚本语法与 Info.plist..."
swift format lint --strict -r Sources Tests Package.swift scripts/verify-update.swift
for script in scripts/*.sh; do
    bash -n "$script"
done
plutil -lint Resources/Info.plist

echo "-> 运行离线测试..."
python3 -B -m unittest discover -s scripts
swift test -Xswiftc -warnings-as-errors

echo "-> 构建通用安装包并校验..."
bash scripts/package.sh "$tag"

archive="build/Lyra-${next_version}-macOS-universal.zip"
sha256="$(awk '{print $1}' "${archive}.sha256")"
echo "-> 校验 Cask 模板渲染..."
bash scripts/render-cask.sh "$next_version" "$sha256" >/dev/null

if [[ "$dry_run" == true ]]; then
    echo ""
    echo "演练完成：全部检查、打包和 Cask 生成均通过（已自动还原工作区文件）。"
    exit 0
fi

git add Resources/Info.plist CHANGELOG.md
if ! git diff --cached --quiet; then
    git commit -m "chore(release): 发布 ${tag}"
fi

git tag -a "$tag" -m "Release ${tag}"
git push origin main --follow-tags

echo ""
echo "已推送 ${tag} 到 origin，GitHub Actions 正在自动构建、发布 Release 并更新 Homebrew Tap。"
if [[ "$has_origin" == true ]]; then
    remote_url="$(git remote get-url origin)"
    echo "远程仓库：${remote_url}"
fi
echo "可用命令实时查看构建进度：gh run watch"
