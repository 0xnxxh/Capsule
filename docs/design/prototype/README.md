# Capsule Precision Workbench Prototype

状态：Design reference / HTML prototype verified

该目录是 `docs/design/00-design-system.md` 的可运行视觉与交互参考，不是生产应用，也不代表 SwiftUI 改造已经 `Implemented` 或 `Verified`。

## 边界

- React、Vite 与 Phosphor Icons 仅用于设计原型，不得加入 `Package.swift` 或生产 App target。
- 原型中的 mock data 只用于演示信息密度、状态层级和交互方式。
- 产品行为、安全、runtime truth、immutable request、cleanup 与执行边界仍以正式产品、工程和安全文档为准。
- 生产 SwiftUI 使用 semantic tokens、自定义 visible styles 与 SF Symbols 实现同等体验，不逐行翻译 React 代码。

## 运行

```bash
cd docs/design/prototype
npm ci
npm run dev -- --host 127.0.0.1 --port 4173
```

打开 `http://127.0.0.1:4173/`。

## 构建验证

```bash
cd docs/design/prototype
npm ci
npm run build
```

`dist/`、`node_modules/` 与 npm cache 不提交。

## 主要入口

- `src/App.jsx`：页面、状态与关键交互参考。
- `src/styles.css`：Dark/Light token、组件尺寸和响应式规则。
- `design-qa.md`：原型视觉与交互 QA 记录。
- `evidence/source-vs-overview.png`：选定方向与最终主界面的并排对比。
