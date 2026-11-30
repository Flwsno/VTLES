+++
summary = "如何在 Linux 上用 Oh My Zsh、fzf、deja、Starship 和 zsh-patina 配置 Z shell。"
categories = ["基础设施"]
tags = ["Terminal", "Shell"]
weight = 20
featureImage = "https://calabruix.es/posts/tooling/zsh/featured.webp"
title = "为新笔记本配置 Zsh：一份 DevOps 日常实践"
date = 2026-07-07
lastmod = 2026-10-12
description = "如何在 Linux 上用 Oh My Zsh、fzf、deja、Starship 和 zsh-patina 配置 Z shell。"
+++

Shell 是系统工程师最重要的工具之一。当你整天在服务器、容器和代码仓库之间切换时，它就是最常用的那个界面。本文记录了我如何在新笔记本上配置 Zsh，每一步都可复现、都锁定了版本——就像我记录其他基础设施工作时的做法。

## 起源

Zsh（“Z shell”）由 Paul Falstad 于 1990 年创建，最初是普林斯顿大学的一个学生项目。它的名字本身就是个小玩笑：它想当字母表里最后一个 shell。随后几十年里，它成长为一个远比课堂作业庞大的东西，从 `ksh`、`bash` 和 `tcsh` 借来不少思路，同时加入了自成一体的补全系统、脚本特性和可配置性。

虽然从 Catalina（2019）起 Zsh 就是 macOS 的默认登录 shell，但在大多数 Linux 发行版里默认仍然是 Bash。

## 为什么用 Zsh

Bash 无处不在，写可移植脚本时它依然是毫不犹豫的默认选择（或者干脆用 `sh`）。但作为**交互式**的日常驱动，Zsh 有几个确实带来差别的特性：

-   **强大得多的补全系统。** Zsh 的 `compinit`/`compdef` 框架不仅能补全文件名，还能补全自带补全定义的工具的子命令、选项和上下文相关的参数。
-   **更好的通配展开。** 扩展 glob 模式和递归 glob（比如 `**/*.py`）开箱即用。
-   **跨会话共享的持久历史。** 多个打开的终端可以实时共享历史记录。
-   **更丰富的提示符脚本能力。** 都是小便利，但能感觉到。
-   **成熟的插件生态。** *Oh My Zsh* 这类框架之所以存在，正是因为 Zsh 的可扩展性天然吸引这种分层方式。

## 安装

第一步很简单，装好 Zsh 并设为默认登录 shell：

```bash
sudo apt install --yes zsh
```

切换之前，值得先确认 Zsh 出现在系统认可的合法登录 shell 列表里：

```bash
grep zsh /etc/shells
```

确认之后，把当前用户的默认 shell 设为它：

```bash
chsh -s $(which zsh)
```

`chsh` 只在你下次登录时生效，所以要确认它真的改对了：

```bash
getent passwd $USER | cut -d: -f7
```

## Oh My Zsh

*Oh My Zsh* 是一个社区维护的框架，架在 Zsh 之上，提供插件管理器、大量主题，以及许多本来要手工配置的东西的合理默认值，例如补全样式、历史记录行为等。它真正的价值在插件生态：数百个社区贡献的插件，为常用工具封装好用的补全和别名，全部通过配置文件里的一个数组开关。

安装它只需要一条脚本：

```bash
sh -c "$(wget https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh -O -)"
exec zsh
```

## 插件

插件是在 shell 进程内执行的 Zsh 代码，通常是别名、函数、补全定义、ZLE（Z-shell 行编辑器）组件、按键绑定和环境变量。框架自带的插件位于 `~/.oh-my-zsh/plugins/`，自定义插件位于 `~/.oh-my-zsh/custom/plugins/`。它们通过在 `~/.zshrc` 配置文件的 `plugins=()` 数组里点名来启用。

独立程序也可以为 Zsh 增加功能，而不必是插件。比如一个能按需输出 Zsh 代码的二进制，通过在 `~/.zshrc` 里 source 那段代码来激活，例如 `source <(tool init zsh)`，它对 *Oh My Zsh* 一无所知（在裸 Zsh 上行为完全一致）。还有些依赖根本不是代码：字体就是字体，不管提示符多依赖它。

下面三个插件都是 *Oh My Zsh* 自带的，启用它们只需在数组里写上名字。自定义插件在目录位于 `~/.oh-my-zsh/custom/plugins/` 之后也是同样的用法，唯一的额外步骤是把它放进去，通常用 `git clone`。

```zsh
plugins=(colored-man-pages git ufw)
```

默认情况下 *Oh My Zsh* 会启用 `git` 插件，它为 *Git* 提供了大量别名（例如 `ga` 等于 `git add`）和若干实用函数（例如 `gbds` 删除所有已被 squash 合并的分支）。我们再加上*彩色 man 页插件*，为 man 页（例如 `man grep`）加上颜色，以及 *UFW 插件*，为管理 Uncomplicated Firewall 提供补全（例如 `sudo ufw status`）。

这些插件在我们打开新 shell 时就会生效。

> 不要把 `zsh-syntax-highlighting` 或 `fast-syntax-highlighting` 加进 `plugins=()` 数组，因为我们会用 `zsh-patina`。

## 配套工具

剩下的配置完全不经过 *Oh My Zsh*。这些是独立的第三方工具：通过 `~/.zshrc` 里的激活行（而不是 `plugins=()` 数组）接入 Zsh 的二进制，以及一个它们渲染图标时依赖的字体。

### fzf

[fzf](https://github.com/junegunn/fzf) 是命令行的通用模糊查找器。接进 Zsh 之后，它把反向历史搜索（`Ctrl + R`）升级成交互式模糊搜索，并增加了模糊的文件与目录补全。我用锁定版本的二进制发布而不是发行版包管理器来安装它，这样版本明确、可复现：

```bash
FZF_VERSION="0.74.5"
wget "https://github.com/junegunn/fzf/releases/download/v${FZF_VERSION}/fzf-${FZF_VERSION}-linux_amd64.tar.gz" \
  --output-document=/tmp/fzf.tar.gz
tar -xzf /tmp/fzf.tar.gz -C ~/.local/bin fzf
chmod +x ~/.local/bin/fzf
rm /tmp/fzf.tar.gz
```

检查已安装版本：

```bash
fzf --version
```

在 Zsh 里启用它只有一行：

```bash
echo 'source <(fzf --zsh)' >> ~/.zshrc
```

### Deja

[Deja](https://github.com/Giammarco-Ferranti/deja) 是 `zsh-autosuggestions` 的替代品。两者都会在光标后画出内联的幽灵文本建议，都能用右方向键接受，但建议背后的模型不同。`zsh-autosuggestions` 只能补全以你已输入内容开头的命令，而 Deja 会综合四个信号给候选打分：模糊子序列匹配、frecency（频次混合一周的近期衰减）、你在当前目录运行过该命令的频繁程度，以及它紧跟在你刚运行的命令之后的概率。

实践中真正拉开差距的是后两项。在某个仓库里输入 `dc`，它会建议该仓库的 `docker compose` 调用；同样两个字母在另一个仓库里则建议别的东西。再比如它知道你在跑完 `just build` 之后多半要跑 `just test`。

它作为跨会话共享的后台守护进程运行，把每次按键的响应保持在 1 毫秒以内，全部状态都存在本地 SQLite 数据库里（数据不出本机）。它以 Go 二进制发布，我们按下面的命令安装：

```bash
DEJA_VERSION="0.4.2"
wget "https://github.com/Giammarco-Ferranti/deja/releases/download/v${DEJA_VERSION}/deja_${DEJA_VERSION}_linux_amd64.tar.gz" \
  --output-document=/tmp/deja.tar.gz
tar -xzf /tmp/deja.tar.gz -C ~/.local/bin deja
chmod +x ~/.local/bin/deja
rm /tmp/deja.tar.gz
```

检查已安装版本：

```bash
deja --version
```

用你现有的历史数据给数据库播种，这样第一个提示符就能用上：

```bash
deja import
```

在 Zsh 里启用它只有一行：

```bash
echo 'source <(deja init zsh)' >> ~/.zshrc
```

默认情况下 *Deja* 把 `Tab` 绑定到一个内联选择器，用来在排序后的候选之间循环。但 `Tab` 已经在驱动 `compinit` 补全系统（这也是我们选 Zsh 而非 Bash 的主要原因之一），同时它还是 *fzf* 的模糊补全触发器（`**` 后按 `Tab`）。

我们可以保留默认，接受 `Tab` 身兼两职——毕竟 Deja 只在屏幕上有建议时才拦截它。但如果你不喜欢 `Tab` 键因为一个看不见的状态而有两种含义，可以把选择器挪到别处，把 `Tab` 完全留给补全。下面几个选项：

1.  `Ctrl + N`，Deja 文档建议的键，不过它通常绑定到 `down-line-or-history`（用 `bindkey | grep '\^N'` 查看）。
2.  `Alt + N`，通常绑定到 `history-search-forward`（用 `bindkey | grep '\^\[n'` 查看）。

两者都已被占用，但在这套配置里失去它们影响都不大：两者都是在历史里向前走，而有 *fzf* 的 `Ctrl + R` 和 *Deja* 自己的建议，我们有更好的办法找回过去执行过的命令。

> 你需要身处 Zsh shell 中才能使用 `bindkey`。

为此，我们要手工编辑 `~/.zshrc`，在 `source <(deja init zsh)` 之前加一个 export：

```zsh
# Use Ctrl + N to cycle through ranked alternatives
export DEJA_CYCLE_KEY='^N'
source <(deja init zsh)
```

若想用 `Alt + N`，把 `'^N'` 换成 `'^[n'`：

```zsh
# Use Alt + N to cycle through ranked alternatives
export DEJA_CYCLE_KEY='^[n'
source <(deja init zsh)
```

> 可以借助 `cat -v` 并按下你想试的组合键来取得对应编码。用 `Ctrl + C` 退出。

在一个全新的提示符下，我们还没输入任何东西时，*Deja* 就已经预测出最可能接下来要跑的命令，并以幽灵文本显示：

-   `→` 接受整个建议，`Ctrl + →` 接受一个词。幽灵文本并不属于当前行：回车执行的是你实际输入的内容，而在空提示符下那什么都不是。要先按 → 才会把建议写进缓冲区。
-   `Ctrl + X` 在本次会话剩余时间里抑制建议。
-   `Shift + →` 和 `Shift + ←` 在 `tight`、`smart`（默认）和 `loose` 之间切换模糊匹配器，控制你输入的字符在候选里允许散开多远。`deja fuzzy` 显示当前设置。

> 如果你更想要一个安静的空提示符，`deja empty off` 可以关掉这个行为。

关于密钥的一点提醒。*Deja* 会把你运行的命令记录到 `~/.local/share/deja/deja.db` 这个明文 SQLite 数据库里。目录权限是 `0700`、文件是 `0600`，但并没有加密。它遵循 Zsh 用来决定哪些不该记住的同一套规则。设置 `setopt hist_ignore_space` 后，以空格开头的行会被两者都丢弃。`HISTORY_IGNORE` 模式的生效方式与 Zsh 完全一致：

```zsh
setopt hist_ignore_space
HISTORY_IGNORE='(*AWS_SECRET*|*--password*|*TOKEN=*)'
```

*Deja* 不会对嵌在普通命令里的秘密做脱敏，例如 `curl -H "Authorization: ..."`，所以行首加空格仍然是可靠习惯。另外注意，被忽略的命令会打断预测链条（它会作为「上一条命令」被丢弃，因此无法间接地重新浮现）。

### FiraCode Nerd Font

*Starship* 和好几个 *Oh My Zsh* 主题都依赖字形，例如 Git 分支图标、语言 logo、状态符号，而这些字形超出了大多数字体自带的 Unicode 范围。[Nerd Fonts](https://www.nerdfonts.com/) 通过给流行的编程字体打补丁、加入这些额外图标集来解决这个问题。我用 FiraCode，只是因为它就是 Starship 官网的默认推荐，而且足够好用：

```bash
NERD_FONT_VERSION="3.5.0"
wget https://github.com/ryanoasis/nerd-fonts/releases/download/v${NERD_FONT_VERSION}/FiraCode.zip \
  ---output-document=/tmp/FiraCode.zip
mkdir -p ~/.local/share/fonts/FiraCode
unzip /tmp/FiraCode.zip -d ~/.local/share/fonts/FiraCode
fc-cache -fv
rm /tmp/FiraCode.zip
```

没有这一步，Starship 的提示符仍然能用，但在本该出现图标的位置你会看到空方块或问号。

### Starship

[Starship](https://starship.rs/) 是一个极简、极快的提示符，在 Bash、Zsh、Fish 等 shell 上行为完全一致。你得到的提示符会自动适配上下文，只在相关时显示当前 Git 分支与状态、检测到的语言运行时及其版本等。例如，下面是它在一个启用了虚拟环境的 Python 仓库里的样子：

```zsh
Projects/myrepo is 󰏗 v0.3.1 via  v3.14.7 (myrepo)
```

安装它只需要一条脚本，和 Oh My Zsh 一样：

```bash
curl -sS https://starship.rs/install.sh | sh
```

> 可以用 `apt install --yes curl` 安装 `curl`。

检查已安装版本：

```bash
starship --version
```

Starship 自带配置预设，既然我们已经装了 Nerd Font，用围绕它构建的预设就很合理：

```bash
mkdir -p ~/.config
starship preset nerd-font-symbols -o ~/.config/starship.toml
```

然后在 Zsh 里启用它：

```zsh
echo 'source <(starship init zsh)' >> ~/.zshrc
```

### zsh-patina

[zsh-patina](https://github.com/michel-kraemer/zsh-patina) 是一个语法高亮器，等同于 `zsh-syntax-highlighting` 或 `fast-syntax-highlighting`，但实现方式不同：它以一个小型后台守护进程运行，在你打开的所有 Zsh 会话间共享，依据命令、文件和目录是否真实存在且可访问来高亮，而不只是靠模式匹配。

它以 `.deb` 包而非 Zsh 插件的形式发布：

```bash
ZSH_PATINA_VERSION="1.11.0"
wget https://github.com/michel-kraemer/zsh-patina/releases/download/${ZSH_PATINA_VERSION}/zsh-patina_${ZSH_PATINA_VERSION}_amd64.deb \
  --output-document=/tmp/zsh-patina_${ZSH_PATINA_VERSION}_amd64.deb
sudo dpkg --install /tmp/zsh-patina_${ZSH_PATINA_VERSION}_amd64.deb
rm /tmp/zsh-patina_${ZSH_PATINA_VERSION}_amd64.deb
```

检查已安装版本：

```bash
zsh-patina --version
```

安装后在 Zsh 里启用它：

```bash
echo 'source <(zsh-patina activate)' >> ~/.zshrc
```

也值得为这个工具本身启用 shell 补全：

```bash
zsh-patina completion \
  | sudo tee /usr/local/share/zsh/site-functions/_zsh-patina \
  > /dev/null
```

### 关于使用 `source`

你可能注意到上面所有激活行都用了 `source <(command)`，而不是文档里更常见的 `eval "$(command)"`。两者效果相同，也就是在启动时运行工具生成的 shell 代码，但我是刻意避开 `eval` 的。

`eval` 把字符串当 shell 代码执行，在「数据」和「指令」之间没有任何隔离——一旦生成的输出被篡改或意外变形，这正是导致 shell 注入的那类模式。`source <(...)` 运行同一段生成的代码，但它是通过进程替换读取的真正的脚本文件，我觉得这既更安全（作为习惯），也更容易检查。

> 你可以先单独运行里面的命令，看看它到底会输出什么，再去 source 它。

## 激活顺序

有一个容易搞错的细节：`~/.zshrc` 里的激活顺序。如果你按上面的顺序执行，由于每条 `echo ... >> ~/.zshrc` 都是追加到文件末尾，而 *Oh My Zsh* 自己的 `plugins=()` 数组和 `source $ZSH/oh-my-zsh.sh` 那一行在文件更靠前的位置，最终顺序是：

1.  *Oh My Zsh* 先加载，连同它的插件。
2.  source *fzf* 的按键绑定与补全。
3.  source *Deja* 的集成，其前面是按键绑定覆盖（可选）。
4.  接着 source Starship 的 `init`。
5.  最后 source *zsh-patina* 的激活。

这并非偶然，不过原因因工具而异。*Starship* 和 *zsh-patina* 都会挂进 Zsh 的提示符与命令执行机制，也就是在每条命令前后运行的 `precmd` 和 `preexec` 钩子。把它们放在文件最末尾，意味着它们包裹的是 *Oh My Zsh* 及其插件已经定义好的东西，而不会被之后加载的东西覆盖。*Deja* 是另一种情况：它包裹的是 ZLE 组件和按键绑定而不是提示符钩子，所以它需要 *Oh My Zsh* 和 *fzf* 先装完各自的绑定，但它必须排在那两个提示符工具之前，好让它们仍能最后说话。

所以，如果你要重组 `~/.zshrc`，请保持这个顺序。举例来说，假设你为某个 *Node.js* 项目装了 [fnm](https://github.com/Schniz/fnm) 并想与 Zsh 集成，`~/.zshrc` 的最后几行会是这样：

```zsh
source <(fnm env --use-on-cd --shell zsh)
source <(fzf --zsh)
source <(deja init zsh)
source <(starship init zsh)
source <(zsh-patina activate)
```

> 如果你决定用别的按键而不是 `Tab` 来循环候选，还会多出一行 `export`。

## Yakuake 标签标题

[Yakuake](https://apps.kde.org/yakuake/) 是 [KDE Plasma](https://kde.org/plasma-desktop/) 的下拉式终端模拟器。它内嵌的 [Konsole](https://apps.kde.org/konsole/) 组件与独立应用完全相同，所以配置文件、配色方案和渲染表现都一致；但它不待在一个窗口里，而是用全局快捷键（默认 `F12`）从屏幕顶部滑下，用完再卷回去。

它来自发行版仓库，所以不像上面那些工具需要锁定版本：

```bash
sudo apt install --yes yakuake
```

和 Konsole 一样，它把会话放在面板底部的标签里。一旦开出六七个标签，默认的 `Shell` 标签就完全没用了。因此我们希望每个标签自己贴标签：shell 空闲时显示我们所在目录的名字（例如 `mywebsite`），忙碌时显示当前在跑的东西（例如 `mywebsite - just build`）。

### 合适的工具

Zsh 本身就有这套机制，*Oh My Zsh* 也有。它的 `lib/termsupport.zsh` 会在每次提示符和每条命令时设置窗口标题与标签标题，格式由 `ZSH_THEME_TERM_TITLE_IDLE` 和 `ZSH_THEME_TERM_TAB_TITLE_IDLE` 决定，并可用 `DISABLE_AUTO_TITLE` 关闭。它的做法和几十年来每个 shell 一样：向终端打印 <abbr title="操作系统命令">OSC</abbr> 转义序列（窗口用 `\e]2;…\a`，标签用 `\e]1;…\a`），让模拟器去解释。

Konsole 会遵守这些序列。Yakuake 会丢弃它们，所以它的标签栏永远收不到任何东西，Konsole 的 `%w` 标签标题格式也就无内容可显示。Yakuake 唯一提供的标签标题接口是 D-Bus（Desktop Bus）。

所以解决方案的形态与 *Oh My Zsh* 相同，只是传输方式变了。我们保留：

-   **`add-zsh-hook`**，Zsh 自带的可自动加载函数，用来把我们的代码挂到 `precmd` 和 `preexec` 钩子上，也就是 *Starship* 和 *zsh-patina* 用的那两个钩子。`precmd` 在每次绘制提示符之前运行（空闲），`preexec` 在按下回车之后、命令执行之前运行（忙碌）。
-   **Zsh 参数展开**，在不启动任何辅助进程的情况下推导出标签。

并把 `print -Pn "\e]…"` 调用换成 `gdbus` 调用。这里没有任何东西是插件，所以不必加进 `plugins=()` 数组，也没有新的二进制要装：`gdbus` 随 GLib（GTK 的 C 工具库）提供，任何 Plasma 桌面上都有。

> 如果你偏好 Qt 的工具，`qdbus6` 以更短的形式接受同样的参数。我用 `gdbus`，因为它在没装 Qt 的机器上也有。

### 这套配置如何工作

Yakuake 的 D-Bus 服务是 `org.kde.yakuake`，它暴露两个我们关心的对象：`/yakuake/sessions` 能告诉我们当前哪个会话是活跃的，`/yakuake/tabs` 能在给定会话 id 的情况下重命名标签。所以我们要写一个分三步走的脚本：

1.  一次性算出自己的会话 id。
2.  定义一个用来重命名的辅助函数。
3.  把这个辅助函数挂到两个钩子上。

把下面的内容加到 `~/.zshrc`：

```zsh
# Yakuake tab labels, set over D-Bus because Yakuake ignores OSC titles
if [[ -n $KONSOLE_DBUS_SESSION ]] && (( $+commands[gdbus] )); then

  typeset -g YAKUAKE_TAB_ID="${${$(gdbus call --session \
    --dest org.kde.yakuake --object-path /yakuake/sessions \
    --method org.kde.yakuake.activeSessionId 2>/dev/null)#\(}%,\)}"

  if [[ $YAKUAKE_TAB_ID == <-> ]]; then

    _yakuake_tab_title() {
      gdbus call --session --dest org.kde.yakuake \
        --object-path /yakuake/tabs \
        --method org.kde.yakuake.setTabTitle \
        "$YAKUAKE_TAB_ID" "$1" > /dev/null 2>&1 &!
    }

    _yakuake_tab_title_precmd()  { _yakuake_tab_title "${PWD:t}" }

    _yakuake_tab_title_preexec() {
      local cmd=${1%% *}
      [[ $cmd == (sudo|doas|env|command) ]] && cmd="$cmd ${${1#* }%% *}"
      _yakuake_tab_title "${PWD:t} - $cmd"
    }

    autoload -Uz add-zsh-hook
    add-zsh-hook precmd  _yakuake_tab_title_precmd
    add-zsh-hook preexec _yakuake_tab_title_preexec
  fi
fi
```

从上往下读：

-   **前置条件。** `$KONSOLE_DBUS_SESSION` 由 Konsole 系终端导出，`$+commands[gdbus]` 是 Zsh 对 `PATH` 中可执行文件的关联数组，在这里按算术求值，所以找到该二进制时为 `1`、否则为 `0`。两者合起来意味着，在不适用它的机器或终端上，整个代码块会被直接跳过。
    
-   **取得会话 id。** 新标签创建时，在里面启动的 shell **就是**活跃会话，所以启动时问一次就能拿到自己的 id，之后再也无需查询。`gdbus` 把返回值打印成 D-Bus 元组，例如 `(5,)`，所以嵌套展开把它削成 `5`：`${…#\(}` 从前面去掉 `(`，`${…%,\)}` 从末尾去掉 `,)`。`typeset -g` 让结果成为全局变量，从而能存活到下面定义的函数里。
    
-   **取值校验。** `<->` 是 Zsh 表示一串数字的 glob 操作符。如果查询失败或返回了意外内容，钩子根本不会被注册，而不会在本次会话之后每次提示符时都发出错误的 D-Bus 调用。
    
-   **辅助函数。** `> /dev/null 2>&1` 丢弃返回值与任何错误，这样失败时不会在提示符上方打印噪音。`&!` 让调用在后台运行**并**与之脱离，于是进程 fork 不会卡在提示符的关键路径上，也不会打印作业通知。代价是两次快速连续的调用没有顺序保证。
    
-   **空闲标签。** `${PWD:t}` 是「tail」修饰符：路径的最后一段，所以 `~/Projects/MyCompany/mywebsite` 变成 `mywebsite`。若要两级，即 `MyCompany/mywebsite`，改用 `${PWD:h:t}/${PWD:t}`。
    
-   **忙碌标签。** `preexec` 里的 `$1` 是按下的完整命令行，`${1%% *}` 从第一个空格开始切掉，留下第一个词。但对包装类命令来说，光第一个词没有信息量——每条 `sudo` 命令都会只显示 `sudo`——所以对这些命令我们再追加第二个词：`${1#* }` 丢掉第一个词，`%% *` 取剩下部分的第一个词，得到 `sudo systemctl`。
    
-   **注册。** `add-zsh-hook` 会追加到 `precmd_functions` 和 `preexec_functions` 数组。这很重要：直接定义 `precmd()` 和 `preexec()` 会悄悄替换掉 *Starship* 或 *zsh-patina* 已经装进去的内容。因为它是追加而非替换，这个代码块也不受上一节顺序规则的影响，只要它位于 *Oh My Zsh* 加载之后即可。
    

### 验证与调整

打开一个标签，手工向 Yakuake 询问活跃会话 id：

```bash
gdbus call --session --dest org.kde.yakuake \
  --object-path /yakuake/sessions \
  --method org.kde.yakuake.activeSessionId
```

像 `(0,)` 这样的元组说明服务可达、代码块会生效。如果什么都没打印，或标签始终不变，有三处值得检查：

1.  **动态标签标题。** Yakuake 的行为设置里有个*动态标签标题*选项，会让它自己管理标签。开着它时，通过 D-Bus 设置的标题要么直接被忽略，要么刚设好就被立刻覆盖。请关掉它。
    
2.  **手工改过名的标签。** 双击重命名标签会把标题钉住，之后针对该标签的 D-Bus 调用就不再生效。
    
3.  **Konsole 窗口。** `$KONSOLE_DBUS_SESSION` 在 Konsole 里也会被导出，所以如果 Yakuake 恰好在运行，从普通 Konsole 窗口启动的 shell 会通过守卫，并跨桌面把 Yakuake 的活跃标签改掉。如果你两者都用，请分别在各自里执行 `echo $KONSOLE_DBUS_SERVICE` 做比较，并把第一个条件收紧为只匹配 Yakuake 的那个。
    

## 验证配置

上面全部跑完之后，开一个新会话，走一遍简短清单，确认每一块都真的能用：

```bash
zsh
getent passwd $USER | cut -d: -f7
deja ping
zsh-patina check
fc-list : family | grep -i "FiraCode"
starship --version
```

其中：

-   `getent passwd ...` 应打印 Zsh 的路径，确认默认 shell 已改成功。
-   `deja ping` 应打印 `pong`。
-   `zsh-patina check` 运行该工具自带的自检。
-   `fc-list ... "FiraCode"` 确认 Nerd Font 变体已安装并注册到 fontconfig。
-   `starship --version` 确认二进制在 `PATH` 上且可达。

如果其中任何一条返回空或报错，先直接检查 `~/.zshrc` 再继续排障——相当多的 shell 配置问题最后发现只是个拼写错误，或者某一步顺序做错了。

可选：注销再登录，然后做这些检查。

## 最后一点

这些工具都不是非用不可，但配置它们一次的成本，与几个月日常使用中省下的时间相比微不足道。我刻意让每个安装步骤都锁定版本并脚本化，好让这套配置能被一模一样地复现。
