# 蹲蹲开发约定

## 并行开发

- 主目录留给 `main`、真机验收和集成。只读检查可以共享；写代码前先看 `git status --short --branch`、`git worktree list` 和最新 `origin/main`。记录基线 SHA、验收条件和任务目录。
- 一个任务一个独立 worktree 和短期 `feat/<主题>` 或 `fix/<主题>` 分支。例如先 `git fetch origin`，再 `git worktree add -b fix/example ../dundun-example origin/main`。不要在其他线程的目录切分支、暂存或清理。
- 涉及登录、资料、好友、同步等共享接口时，先约定错误码、旧版行为和数据可见范围。先合并被依赖的接口，再集成相关功能。每个可独立验证的改动单独提交，只暂存本任务文件。
- 仓库公开。不得提交或在 PR 中粘贴凭据、真实手机号、审核联系方式、生产数据库或未脱敏的截图和日志。

## 验证与合并

- 对照最新 `origin/main` 检查变更和 `git diff --check`。按影响范围执行 `swift test`、`npm ci --ignore-scripts --prefix Server` 和 `npm test --prefix Server`（Node 24）。客户端改动按 `.github/workflows/ci.yml` 构建 Release，核对 iPhone 和内嵌 Watch 可执行文件。
- 账号改动覆盖未保存昵称和旧用户重登；排行榜覆盖历史选择、退出后双方不可见、重新加好友和旧客户端。竞赛验证发起、接受、开赛、计分和结算。同步验证断连重连后不重复入账。区分自动测试和真机待验项。
- 功能线程按 PR 模板交接。集成时确认目标分支、PR 最新 SHA 和两项必需检查均通过，按用户授权合并，不绕过保护。合并后核对远端 `main` SHA，主目录仅快进更新。
- 清理前确认无其他线程、未合并 PR、未提交或需保留的忽略文件，且分支提交已在 `origin/main`。先 `git worktree remove`，再 `git branch -d`；远端仅删除已核对 SHA 的已合并分支。不能确认就保留。

## 部署与 TestFlight

- 由一个发布线程管理线上部署、构建号和提交审核。按用户授权执行。固定已通过 CI 的 `origin/main` SHA，在干净的独立目录归档。逐项核对计划修复已合入；发现遗漏先补 PR。确认手机与手表版本、构建号一致。
- 有服务端依赖时，先核对线上版本、备份和回退路径，验证旧客户端与新服务、新客户端与旧服务。不得扩大旧账户的数据可见范围。先部署兼容服务并验证，再分发依赖它的客户端。
- 参照 `docs/TestFlight.md`，默认使用允许后续外测的构建，先内测；明确要求仅内部时才限制为 Internal Only。以 Apple 实际接收的构建号为准，分别说明上传、内测、提审、审核和邀请状态。撤审、停包、对外邀请需有明确授权。
- 默认先执行 `python3 scripts/release.py check`。按 `docs/TestFlight.md` 分步归档、上传；线上运行文件不一致时停止。确认 Apple 处理完成后按原发布记录打 `tf/<版本>-<构建号>` 附注标签，不覆盖同名标签。发布脚本改动运行 `python3 scripts/test_release.py`。
- 交接记录版本与构建号、客户端及服务端 SHA、CI、真机结果和已知问题。历史构建缺少可靠源码快照时明确标注。
