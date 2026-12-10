; 净书阁 · NSIS 安装钩子
; 需求 8：安装程序默认装到第二个盘（D 盘），没有 D 盘则用 C 盘；允许用户在安装界面修改。
;
; 关于给 AI 用的那个入口（jingshuge-ai.exe）：
;   它作为 sidecar 跟安装包一起装进同一个目录，就在界面程序旁边，不做任何复制。
;   AI 直接调用这个命令行即可（MCP 服务已移除，不再写任何客户端配置）。
;   它跟安装目录一起装、一起删。

!macro NSIS_HOOK_PREINSTALL
  ; 只在「全新安装」时改默认目录，避免覆盖用户已选的路径
  ${If} $INSTDIR == ""
    ${If} ${FileExists} "D:\"
      StrCpy $INSTDIR "D:\净书阁"
    ${Else}
      StrCpy $INSTDIR "$PROGRAMFILES64\净书阁"
    ${EndIf}
  ${EndIf}

  ; fonts\ 完全由安装包管理（用户自选字体存在程序数据里，不放这儿）。
  ; 每次装之前清空：字体换了文件名时，旧文件不会留在盘上变成多余的重复副本。
  ; 0.7.1 改字体名（jsh-*.ttf → source-han-*.otf 等）就因为没这步，旧五份留在了安装目录。
  ${If} ${FileExists} "$INSTDIR\fonts\*.*"
    RMDir /r "$INSTDIR\fonts"
  ${EndIf}
!macroend

!macro NSIS_HOOK_POSTINSTALL
!macroend

!macro NSIS_HOOK_PREUNINSTALL
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
!macroend
