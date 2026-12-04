# 镜像说明 / Mirror notes

本仓库是 [LibreStatic/LibreWrist](https://github.com/LibreStatic/LibreWrist) 的**只读镜像**，保留完整 git 历史，并额外包含：

- [README.zh-CN.md](README.zh-CN.md)：上游 README 的中文翻译；
- 上游 README 链接到的全部文档的中文翻译，一律以同名 `*.zh-CN.md` 放在原文旁边：
  - `docs/`：architecture、patches、installation、health-sdk、health-tracking-protocol、
    spo2-adapter、ecg-calibration、bp-calibration、spo2-calibration、ihrn-adapter、
    samsung-health-survey、shealth-watch-survey
  - `apks/README.zh-CN.md`、`patcher-app/THIRD_PARTY.zh-CN.md`、`shm-bridge/README.zh-CN.md`
- 本文件和 `sync-upstream.sh`。

英文原文件**一个都没改**（`README.md` 顶部只加了一行指向中文版的链接），所以与上游同步时不会在文档上产生冲突。

代码与上游完全一致，未做任何修改。上游以 MIT 许可发布，见 [LICENSE](LICENSE)；版权归原作者所有。

- 上游仓库：<https://github.com/LibreStatic/LibreWrist>
- 上游问题反馈：<https://github.com/LibreStatic/LibreWrist/issues>
- Gitee 同步副本：<https://gitee.com/idealismo10/LibreWrist-zh>

补丁、构建、安装方面的问题请提到**上游** issue 区，本站镜像不处理。译文若有偏差，以 [英文原文](README.md) 为准。

## 发行版（Releases）

已同步上游 67 个发行版的**标题和说明文字**（GitHub 与 Gitee 都是）。**APK 附件没有搬运**：上游声明这些 APK 仅供个人使用、不对外分发，且全量约 5.5 GB。每个发行版说明末尾都给出了对应上游下载页链接。

需要 APK 时请到：

- <https://github.com/LibreStatic/LibreWrist/releases>

## 如何与上游同步

在仓库根目录执行：

```bash
./sync-upstream.sh
```

脚本会抓取上游所有分支与标签，把本地分支快进到上游，然后把**本仓库独有的翻译提交**重新排到最上面（rebase），最后推送到两个远端。

手动做法等价于：

```bash
git remote add upstream https://github.com/LibreStatic/LibreWrist.git   # 只需一次
git fetch upstream --prune
git rebase upstream/main          # 保留本仓库的翻译提交在最前面
git push github main
git push gitee  main
```

首次推送时远端可能还没有 `main`，用 `git push github HEAD:main` 即可。

如果 `git rebase` 在 `README.md` 上冲突（上游改了开头几行）：保留上游的正文，只把

```markdown
> 中文版：[README.zh-CN.md](README.zh-CN.md)
```

这一行重新放回 `# LibreWrist` 标题下方，然后 `git rebase --continue`。

## 推送远端

| 远端名 | 地址 |
|---|---|
| `github` | <https://github.com/idealismo10/LibreWrist-zh.git> |
| `gitee` | <https://gitee.com/idealismo10/LibreWrist-zh.git> |

```bash
git push github main
git push gitee main
```
