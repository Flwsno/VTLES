+++
summary = "fif 把 fzf、ripgrep 和 bat 组合成一个在文件内做模糊搜索的工具，每个匹配都有即时、带语法高亮的上下文预览。"
categories = ["基础设施"]
tags = ["Terminal", "Shell"]
weight = 19
featureImage = "https://calabruix.es/posts/tooling/fif/featured.webp"
title = "用 fif 做模糊搜索，快速定位文件中的文本"
date = 2026-09-04
lastmod = 2026-10-12
description = "fif 把 fzf、ripgrep 和 bat 组合成一个在文件内做模糊搜索的工具，每个匹配都有即时、带语法高亮的上下文预览。"
+++

[fif](https://github.com/roosta/fif) 是「Find In Files」的缩写，一个让文本搜索真正变得可交互的 Zsh 小工具。不必再用 `grep` 或 `rg`（*ripgrep*）跑一遍，然后对着满屏匹配行硬看——`fif` 会把每一个匹配交给 `fzf` 做模糊过滤，并在列表收窄的同时，实时展示带语法高亮的上下文预览。

它只是一层薄薄的胶水，把几个单独用就已经很好用、而且很可能已经装在系统里的工具粘在一起：`fzf` 驱动模糊列表，`ripgrep` 负责真正的文本检索，`bat` 用语法高亮渲染预览窗格，而不是一片平铺的文本。

## 依赖

要让 *fif* 表现出本文描述的效果，需要三样东西：

1.  [fzf](https://github.com/junegunn/fzf)，一个通用的命令行模糊查找器。把任何列表（文件、shell 历史、运行中的进程、git 分支）交给它，它就能把列表变成随打随筛的交互界面。它根本不知道「文本搜索」是什么，只负责过滤和展示交给它的东西。在 `fif` 里，`fzf` 就是那个界面本身：`rg` 找到的每个匹配都被灌进 `fzf` 的模糊列表，而 `fif` 正是挂接到 `fzf` 自己的预览窗格机制上，在结果旁边展示带语法高亮的上下文。
    
2.  [ripgrep](https://github.com/BurntSushi/ripgrep)（`rg`）是面向行的文本搜索工具，功能和 [GNU Grep](https://www.gnu.org/software/grep/)（`grep`）、[Silver Searcher](https://github.com/ggreer/the_silver_searcher)（`ag`）在同一范畴，但为速度而生，并且默认就会遵循 `.gitignore`、`.ignore` 和隐藏文件的约定，无需额外指定。在 `fif` 里，真正执行文本搜索的是 `rg`：它产出匹配行列表，喂给 `fzf`。它的速度让模糊列表在很大的目录树上依然跟手，而它对 `.gitignore` 的识别，让无关目录（比如虚拟环境、构建产物）自动被排除，无需手工设置排除规则。
    
3.  [bat](https://github.com/sharkdp/bat) 是带语法高亮、Git 修改标记栏和行号的 `cat` 替代品，构建在许多编辑器共用的同一套语法定义库之上。在 `fif` 里，渲染预览窗格的是 `bat`：每个匹配都带着文件真实的语法高亮、在上下文中展示，于是一眼就能分辨某处是变量定义、注释还是模板引用。
    

### Debian 软件包

从 Debian 仓库安装 `rg` 和 `bat`：

```bash
sudo apt install --yes bat fzf ripgrep
```

继续之前有一件事值得知道：Debian 把 `bat` 的可执行文件改名成了 `batcat`，因为 `bat` 这个名字已被另一个无关的软件包占用。而 `fif` 是通过寻找字面名为 `bat` 的二进制来决定是否用它渲染预览窗格的，所以我们用一个符号链接解决：

```bash
mkdir --parents ~/.local/bin
ln --symbolic /usr/bin/batcat ~/.local/bin/bat
```

只要 `~/.local/bin` 在 `$PATH` 中排在 `/usr/bin` 之前，此后 `bat` 就能被 `fif` 以及任何期待上游二进制名的程序正确解析。

用下面的命令检查已安装版本：

```bash
bat --version
fzf --version
rg --version
```

### 二进制文件

Debian 自己的软件包是用「新」换「稳」：某个版本一旦进入发行版，就会在整个发行版生命周期内保持那个版本，经过测试并冻结——这也正是上面那条 `sudo apt install` 对大多数场景是合理默认的原因。如果你确实想要上游最新版本，这两个项目都在 GitHub releases 页面提供预编译的静态链接二进制，把指定版本装进 `~/.local/bin` 是个干净的替代方案。

> 这条路线**取代**上面的 `apt install` + 符号链接方案，而不是与之并存。

*bat*，来自[发布页](https://github.com/sharkdp/bat/releases/latest)：

```bash
BAT_VERSION="v0.26.1"
wget "https://github.com/sharkdp/bat/releases/download/${BAT_VERSION}/bat-${BAT_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
  --output-document=/tmp/bat.tar.gz
tar -xzf /tmp/bat.tar.gz -C ~/.local/bin --strip-components=1 "bat-${BAT_VERSION}-x86_64-unknown-linux-musl/bat"
chmod +x ~/.local/bin/bat
rm /tmp/bat.tar.gz
```

这条路线不需要 `batcat` 符号链接（二进制本来就叫 `bat`）。

*fzf*，来自[发布页](https://github.com/junegunn/fzf/releases/latest)：

```bash
FZF_VERSION="0.74.5"
wget "https://github.com/junegunn/fzf/releases/download/v${FZF_VERSION}/fzf-${FZF_VERSION}-linux_amd64.tar.gz" \
  --output-document=/tmp/fzf.tar.gz
tar -xzf /tmp/fzf.tar.gz -C ~/.local/bin fzf
chmod +x ~/.local/bin/fzf
rm /tmp/fzf.tar.gz
```

*ripgrep*，来自[发布页](https://github.com/BurntSushi/ripgrep/releases/latest)：

```bash
RG_VERSION="15.2.0"
wget "https://github.com/BurntSushi/ripgrep/releases/download/${RG_VERSION}/ripgrep-${RG_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
  --output-document=/tmp/ripgrep.tar.gz
tar -xzf /tmp/ripgrep.tar.gz -C ~/.local/bin --strip-components=1 "ripgrep-${RG_VERSION}-x86_64-unknown-linux-musl/rg"
chmod +x ~/.local/bin/rg
rm /tmp/ripgrep.tar.gz
```

用下面的命令检查已安装版本：

```bash
bat --version
fzf --version
rg --version
```

## 安装

把仓库克隆到 *Oh My Zsh* 的自定义插件目录：

```bash
git clone https://github.com/roosta/fif ~/.oh-my-zsh/custom/plugins/fif
```

然后在 `~/.zshrc` 里把 `fif` 加入 `plugins` 数组：

```zsh
plugins=(colored-man-pages fif git ufw)
```

*Oh My Zsh* 的插件加载器会自动 source 该目录下任何名为 `<插件名>.plugin.zsh` 的文件（仓库里已经带了 `fif.plugin.zsh`，与文件夹名完全对应）。不需要手动加 `source` 行。

重新加载 shell，或打开一个新终端，`fif` 就可用。`fif` 没有 `--version` 参数，不过可以用下面的命令查看版本：

```bash
echo $_FIF_VERSION
```

## 配置

`fif` 暴露的环境变量比大多数人会用到的多得多。其中三个值得专门设置：

| 变量 | 用途 |
| --- | --- |
| `FIF_RG_OPTS` | 传给 `rg` 的选项，用于结果拼接这一步（颜色、隐藏文件等） |
| `FIF_FZF_OPTS` | 叠加在 `$FZF_DEFAULT_OPTS` 之上，作用于模糊列表本身 |
| `FIF_EDITOR_SCRIPT` | 指向一个脚本，用非 `$EDITOR` 默认行为的方式打开匹配到的文件/行 |

由于 `fif` 现在是通过 *Oh My Zsh* 的 `plugins` 数组加载的，这些变量必须在 `source $ZSH/oh-my-zsh.sh` **之前**设置（正是那一行真正 source 了 `fif.plugin.zsh`，并在那时读取这些变量）。

把下面这段加到 `plugins` 那一行的上方：

```zsh
fif_rg_opts=(
  --hidden
  --color always
  --colors=match:none
  --colors=path:fg:blue
  --colors=line:fg:yellow
)

plugins=(colored-man-pages fif git ufw)

source $ZSH/oh-my-zsh.sh
```

只有当 `$EDITOR` 的默认行为（配合 Vim 开箱即用）不符合实际所用编辑器时，`FIF_EDITOR_SCRIPT` 才值得设置。脚本接收两个参数：匹配到的行号，然后是文件路径。这样任何自带「跳转到行」参数的编辑器都能接进来，而不必改 `fif` 本身。

## 用法

不带参数运行 `fif` 会从当前目录搜索所有文件，也可以限定到某个文件或路径：

```bash
fif ~/Projects/mywebsite
```

*fif* 会扫描该目录并呈现界面。开始输入后，不管输入什么，它都会立刻给出结果。以下是默认快捷键：

| 快捷键 | 动作 |
| --- | --- |
| `↑`、`↓` | 在匹配列表中上下移动选择 |
| `Enter` | 确认并在该位置打开文件 |
| `Ctrl-s` | 切换排序 |
| `Ctrl-p` | 切换预览窗格 |

> 按下回车的瞬间，你就离开了 *fif*、进入了默认编辑器，所以此后要用编辑器的快捷键。

一堆各自带 `.venv/` 的 Python 项目，正是 `rg` 的 `.gitignore` 识别能力大显身手的地方。只要 `.venv/` 出现在 `.gitignore` 里（它本来就该在里面），全树搜索就永远不必在虚拟环境安装的软件包里跋涉才能找到真正的源码。输入函数名的一个片段，比如 `datetime`，就能跨所有练习目录实时过滤，每个 `.venv/` 都被静默排除。无需 `--exclude` 参数，也无需手工剪枝。

更进一步：在这样的代码库里搜索 `django-environ` 的访问器（例如 `DATABASE_URL`），正是 `bat` 预览窗格的价值所在。对这个字符串做纯文本匹配，无论它出现在 `config/settings.py` 里作为带类型的访问器调用、在 `.env.example` 里作为朴素的 `KEY=value` 行，还是在 `compose.yaml` 里作为 YAML 的 `environment:` 条目，看起来都一模一样。`fif` 的预览按各自的真实语法渲染，于是一眼就能看出哪个是 Python 赋值、哪个是 shell 变量、哪个只是躺在注释里——一个文件都不用打开。

`FIF_EDITOR_SCRIPT` 指向一个小脚本，它接收两个参数（先是匹配行号，再是文件路径）并决定如何打开。由于 [VS Codium](https://vscodium.com/) 的 `codium` 可执行文件支持 `--goto FILE:LINE` 语法，如果我们想用它当编辑器，指向它的自定义脚本只有一行：

```bash
codium --goto "${2}:${1}"
```

为此，先建一个长期存放脚本的位置：

```bash
mkdir --parents ~/.config/zsh/scripts
```

然后创建 `codium.sh` 脚本：

```bash
cat > ~/.config/zsh/scripts/fif-codium.sh << 'EOF'
#!/usr/bin/env bash
codium --goto "${2}:${1}"
EOF
```

赋予可执行权限：

```bash
chmod +x ~/.config/zsh/scripts/fif-codium.sh
```

再在 `~/.zshrc` 里、`plugins` 那一行之前、与 `fif_rg_opts` 一起，把 `FIF_EDITOR_SCRIPT` 指向它，好让它在 `fif.plugin.zsh` 被 source 的那一刻就被读到：

```zsh
export FIF_EDITOR_SCRIPT="$HOME/.config/zsh/scripts/fif-codium.sh"
fif_rg_opts=(
  --hidden
  --color always
  --colors=match:none
  --colors=path:fg:blue
  --colors=line:fg:yellow
)

plugins=(colored-man-pages fif git ufw)
```

这样一来，在匹配项上按 `Enter`，就会在 VS Codium 里打开那个文件并跳到那一行。

## fif 的定位

有必要把 `fif` 替代了什么、没替代什么说清楚。`fzf` 自带的 `Ctrl-R` 绑定搜索的是 shell **历史**（已经执行过的命令），而 `fif` 搜索的是文件**内容**，是完全不同的语料。而相对朴素的 `rg` 来说，`fif` 并没有做任何 `rg` 自己做不到的事。它增加的是模糊、可交互的收窄，以及实时预览——把一次「搜索」变得更接近「浏览」，而不是读一份静态的匹配清单。

## 查找文件

`fif` 解决的是在文件内找文本。[fd](https://github.com/sharkdp/fd) 解决相邻的问题：按**文件名**快速找文件，具备与 `rg` 一样的 `.gitignore` 识别、一样的「无需参数」默认值。与 `bat` 同一作者，与 `rg` 同一套理念，是 `fif` 的绝佳搭档。三者一起装上，正好覆盖「找文件」「找文本」「好看地读文件」，彼此没有重叠：

```bash
sudo apt install --yes fd-find
```

在 Debian 上，这个二进制被装成 `fdfind`，原因与 `bat` 变成 `batcat` 相同（名字冲突）。同样的符号链接技巧适用：

```bash
ln --symbolic /usr/bin/fdfind ~/.local/bin/fd
```

和前面一样，如果你更想要最新版本，也可以直接装二进制（并跳过符号链接）：

```bash
FD_VERSION="v10.5.0"
wget "https://github.com/sharkdp/fd/releases/download/${FD_VERSION}/fd-${FD_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
  -O /tmp/fd.tar.gz
tar -xzf /tmp/fd.tar.gz -C ~/.local/bin --strip-components=1 "fd-${FD_VERSION}-x86_64-unknown-linux-musl/fd"
chmod +x ~/.local/bin/fd
rm /tmp/fd.tar.gz
```

用下面的命令检查已安装版本：

```bash
fd --version
```

回到本文前面的 `.venv/` 例子：我们可以用 `fd` 列出 Python 项目树里所有 `.py` 文件，每个网站或练习目录下的 `.venv/` 都会被自动跳过——这正是 `fif` 通过 `rg` 所依赖的同一套 `.gitignore` 识别，只不过用于按文件名查找，而不是在文件内搜索：

```text
fd --extension py . ~/Projects/mywebsite
```

`--extension py` 与路径之间那个 `.` 不是在装样子，它承担着实实在在的职责。`fd` 的参数顺序是 `fd [PATTERN] [PATH...]`，也就是说第一个位置参数永远被当作搜索模式，绝不会被当作路径。去掉这个 `.`，`fd` 就会试图把 `~/Projects/mywebsite` 本身当成模式；而这个字符串含有 `/`，`fd` 会直接拒绝，因为带路径分隔符的模式永远不可能匹配单纯的文​件名。`.` 通过充当「匹配一切」的模式绕开了这一点（作为正则表达式它匹配任意单个字符，而每个文件名至少有一个字符，所以匹配一切），让 `--extension` 过滤器去做真正的收窄，同时让路径参数落到它该去的位置。
