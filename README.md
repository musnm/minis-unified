# Minis Unified — Pro + ModKit

独立的社区整合工程，以完整 Pro 应用为主体，ModKit 作为补充。应用源代码直接位于 `src/ios`，不依赖构建时从其他仓库拼接设置页。原项目、许可证及第三方声明保留；本工程不是 OpenMinis 官方发行版。

## 整合规则

- 保留 Pro 的提供商、模型组、子 Agent、工具、优化、Soul、记忆、MCP、环境、存储、网络、同步、权限及其他原有功能。
- 中转站在提供商组，GitHub 和思维在 Agent Runtime，宿主访问在开发者，逆向分析和目标 App 在逆向工具；不另设“扩展功能”集合。
- 工具页保留 Pro 的引擎模式和代码区域控制，增加默认自动 JIT；上下文窗口复用 Pro 的容量计算与压缩流程，自动压缩只有 Pro 的一个开关。
- 抓包和流量改写已移除，不随 ModKit 补充恢复。
- 入口使用原生分组、彩色图标和组尾说明。ModKit 参考/辅助源码在 `vendor/modkit`；真正参与应用构建的是 `src/ios` 中的集成代码。

## 构建与下载

构建说明见 [BUILDING-UNIFIED.md](BUILDING-UNIFIED.md)，原生依赖从源码构建的 workflow 和最终 IPA workflow 均在本仓库。成功的最终构建发布到本仓库 Releases，包含 IPA、SHA-256、源码提交和签名报告；GitHub 自动附加对应源码归档。

```sh
git clone --recurse-submodules https://github.com/musnm/minis-unified.git
cd minis-unified
python3 source-build/check_runtime_repairs.py .
```

## 验证边界

源码检查、针对性宿主/上下文测试、Swift 语法、Release archive、签名、arm64、ZIP 和 SHA-256 在构建流程中验证。实际 iOS 启动、JIT、宿主系统文件访问、Root、目标 App 枚举和反编译需要真机验证，报告不会把这些标为已通过。

JIT 默认在系统/签名允许时自动初始化，只有已安装翻译器区域才显示“已启用”；失败保留 gadget 回退。签名包含某个 entitlement 不代表当前 iOS 已授予运行能力。面向适用的 TrollStore/越狱安装，不保证普通重签安装具有这些权限。

## 来源与许可

来源提交记录在 [SOURCE_ORIGINS.md](SOURCE_ORIGINS.md)。保留 [上游 README](README.upstream.md)、[LICENSE](LICENSE)、[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) 和 ModKit 原有声明。`source-build/provenance.json` 仅为导入基线的历史记录；每份新构建的精确来源在随包 `build-provenance.json` 中。
