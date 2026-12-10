# 原型服务（只给验收 / 浏览器调试用）

```bash
node 原型服务/server.js        # 127.0.0.1:8777
```

前端文件**不再复制**：`server.js` 直接读 `../源码/src`（T16 · 第四十一棒）。

以前这里有一份 `src/` 副本，改完界面忘了 `cp`，e2e 测的就是旧代码 ——
第二十七棒的「engine.js 落后一版、缺 splitInlinePoem」就是这么来的。
现在没有第二份：改 `源码/src` 立刻生效，`run_all.mjs --with-e2e` 测的就是真代码。

`bin/` 放 boko 转换器，导出 AZW3 / KFX 时调用。
