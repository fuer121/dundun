# 蹲蹲猴 · 01　造型试样

[本地评审页](../../docs/MomoLab/index.html) · [站姿与脸](../../docs/MomoLab/Lineup.jpg) · [转面与灰模](../../docs/MomoLab/Sculpt.jpg) · [动作](../../docs/MomoLab/Motion.webp)

用 Blender 4.5 LTS 打开 A / B / C.blend。模型、颜料属性、材质节点、关键帧和灯光内置。时间轴 30 fps，1 站立，7 眨眼，32 蹲底，52 闭眼，60 呼气，72 回到准备。`Centre` 是躯干重心，`Atlas` 是头部，`Spring` 是尾巴。头部网格带脸颊挤压和上提形态键，眼睑、眉、口缝另有形态键，注视位置在 Optical enamel 的 Distance 节点上。三版共用动作节拍与鞋楦，脸型、眉眼、躯干宽度、手臂路径、色材和布光按方案调整。

在仓库根目录使用 [已有环境](../README.md)。下例从保存的场景重渲染 B。分别替换为 Old、A、C 可重做其余列。`LOAD=1` 读取手工编辑版。去掉 LOAD 改为根据 sculpt.py 临时建模；仅设置 `SAVE=1` 且不设 LOAD 才会重建并覆盖对应试样源文件。

```sh
LOAD=1 .build/clayenv/bin/python Art/MomoLab/render.py B 2048 16 hero face front turn side low release clay
.build/clayenv/bin/python Art/MomoLab/motion.py A B C
.build/clayenv/bin/python Art/MomoLab/proof.py Old A B C
.build/clayenv/bin/python Art/MomoLab/proof.py
```

站姿、特写长边 2048，其余 1024。正交全身取景固定高度 5.04，站姿和蹲底方位角 25°，面部 9°。旧版保留原始头部姿态，完成帧取旧场景第 20 帧。PNG 为 Cycles 透明直出；JPG 使用统一灰蓝渐变，以鞋底 alpha 定位合成接触影。动画取保存的场景相机，隔帧渲染 240×320，供动作评审。端侧小图是新机位的压缩试样，并未替换包内帧。评审页用 macOS 字体以外的系统字体也可打开；重新排对比图需要 macOS 的 Avenir Next 与 Hiragino Sans GB。
