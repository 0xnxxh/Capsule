# ADR

状态：Draft  
最后更新：2026-07-08

## 目标

`adr/` 用于记录 Architecture Decision Record。

只有当决策影响持久化、安全、隐私、分发、跨模块接口或替换成本时，才创建 ADR。普通待定事项先放在 `docs/engineering/01-decision-log.md`。

## 文件命名

```text
NNNN-short-title.md
```

示例：

```text
0001-choose-ssh-library.md
0002-local-store-encryption.md
0003-direct-download-distribution.md
```

## 模板

```md
# ADR NNNN: 标题

日期：YYYY-MM-DD  
状态：Proposed / Accepted / Superseded

## 背景

...

## 决策

...

## 影响

...

## 备选方案

...

## 验证

...
```
