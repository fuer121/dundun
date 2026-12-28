# 蹲蹲 · 图标与历史素材

当前图标使用[戴墨镜的深蹲猴](Squat.svg)。iPhone 和 Apple Watch 分别沿用 [Phone.png](LegacyIcons/Phone.png) 和 [Watch.png](LegacyIcons/Watch.png)，均为 1024 × 1024 不透明图片。手表版为圆形裁切预留了更多空间。

![手机与手表图标](IconPreview.png)

「我的」档案盒使用[透明底矢量图](../Phone/Assets.xcassets/SquatMonkey.imageset/SquatMonkey.svg)，来自同一源稿，去掉了黄绿色底和外围留白。下文仅记录旧版美术资产，不随 App 打包。

## 旧版 Blender 角色资产

[蹲蹲猴](momo.blend) · [蹲蹲兔](bunny.blend) · [橘子水豚](capy.blend) · [吐司柴](shiba.blend) · [泳镜鸭](duck.blend) · [竹叶熊猫](panda.blend) · [半醒猫](tabby.blend) · [阿凯](kai.blend) · [阿阳](sunny.blend) · [九位伙伴动作预览](../docs/Squat.gif)

用 Blender 4.5 LTS 打开场景，切到相机视图，拖动时间轴即可查看。九个场景都内置网格、曲线、材质、相机、灯光和关键帧，不依赖外部贴图。`Spine` 带动衣服和头部，腿根据髋、踝与骨段长度求解膝盖位置，脚掌固定在地面。

默认伙伴蹲蹲猴沿用原有 ID `momo`。青绿发带上的两拍标记、心形面颊、卷尾和眼睑由 [monkey.py](monkey.py) 生成；眼睑和嘴角用形态键改变表情。[cast.py](cast.py) 处理其他三位的五官和表情，例如阿凯下蹲时收起笑容。兔耳有独立的旋转关键帧。

新增五位伙伴各有一个可缩小识别的笑点：水豚顶着会轻晃的小橘子；柴犬吐出一截舌头、蹲下收回；鸭把泳镜推到额头、扁嘴很严肃；熊猫叼着会翘起的竹叶；英短猫一只折耳、半眯眼、尾巴有环纹。它们分别由 [capy.py](capy.py)、[shiba.py](shiba.py)、[duck.py](duck.py)、[panda.py](panda.py)、[tabby.py](tabby.py) 生成。

材质使用生成坐标的细颗粒噪声：脸和皮肤只保留低幅度的陶土颗粒，卫衣、罗纹和发带使用更细的织物起伏，并通过柔和的侧逆光拉开边缘。每帧不再烘焙一块独立椭圆阴影；应用在角色画布底部绘制双鞋接触影和外侧半透明 penumbra，保持运动时脚底稳定，也避免额外图片开销。

| Blender 帧号 | 导出文件编号 | 用途 |
| --- | --- | --- |
| 1–17 | 0–16 | 九位伙伴共用。第 1 帧站立，第 9 帧半蹲，第 17 帧蹲底；起身时反向读取。 |
| 18–20 | 17–19 | 仅供 iPhone 上的蹲蹲猴在站稳后轻点头、眨眼。它们是单独的收尾动作，不直接接在蹲底后。 |

## 重新导出

本目录保留历史导出说明。仅重做素材时，才需要在仓库根目录准备 Python 3.11 环境。这里使用 Blender 官方的 `bpy` 和 Cycles CPU 离线渲染。

```sh
uv venv --python 3.11 .build/clayenv
uv pip install --python .build/clayenv/bin/python 'bpy==4.5.9' 'Pillow==13.0.0' 'numpy<2'
```

**从现有场景渲染**。在 Blender 里手工修改过模型时，先保存 `.blend`，再按以下顺序执行。[render_scenes.py](render_scenes.py) 读取每个场景到 `frame_end`，将透明 PNG 写到 `.build/poses/<角色>/`，不改源文件。

```sh
.build/clayenv/bin/python Art/render_scenes.py
.build/clayenv/bin/python Art/icon.py
.build/clayenv/bin/python Art/export.py
```

**从代码重建模型**。如果改的是造型脚本，把上面的第一条命令换成以下命令，再运行 `icon.py` 和 `export.py`。这会**覆盖九个同名 `.blend` 文件**。当前主角使用 608 高度、12 次采样，其他伙伴也用 608 高度、12 次采样以保持纹理和阴影的统一；调试时可降低到 8 次采样。

```sh
.build/clayenv/bin/python Art/studio.py momo bunny capy shiba duck panda tabby kai sunny --height 608 --samples 12
```

只比较造型时，运行 `.build/clayenv/bin/python Art/studies.py`，在 `.build/monkey/` 查看 `amber`（黄帽）、`jade`（青绿发带，采用）和 `cocoa`（不戴头饰）三幅肖像。对比稿不进应用包。

[icon.py](icon.py) 从每个场景的站姿单独取景，渲染 660×660 半身像和一枚 1024×1024 蹲蹲猴图标。[export.py](export.py) 检查画布、透明边界、脚底高度和下沉幅度，再生成以下资源，并更新历史文档动图。

- `Phone/Poses`：165 张 360×480 透明 WebP 动作帧，另有 9 张 `portrait.webp`，供选角页近景与头像共用。
- `Watch/Poses`：153 张 132×176、256 色 PNG，只含九组下蹲姿势。
