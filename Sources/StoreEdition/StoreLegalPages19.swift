#if STORE_EDITION
import UIKit

/// v1.9 合规页：隐私政策 / 致谢与署名 / 开源许可证。
/// 设置「关于」组可达。圣诞小镇 CC-BY 署名在此可见呈现
/// （此前只藏在 ChristmasWeb HTML 注释里，不合规）；
/// OFL/MIT/ISC/Apache 许可证文本随包附全文。
final class StoreLegalPageViewController: UIViewController {

enum Page {
case privacy, credits, licenses
var title: String {
switch self {
case.privacy: return "隐私政策"
case.credits: return "致谢与署名"
case.licenses: return "开源许可证"
}
}
var body: String {
switch self {
case.privacy: return StoreLegalText.privacy
case.credits: return StoreLegalText.credits
case.licenses: return StoreLegalText.licenses
}
}
}

private let page: Page
init(page: Page) {
self.page = page
super.init(nibName: nil, bundle: nil)
modalPresentationStyle = .fullScreen
}
required init?(coder: NSCoder) { fatalError("init(coder:)")}

override func viewDidLoad() {
super.viewDidLoad()
overrideUserInterfaceStyle = .dark
view.backgroundColor = UIColor(white: 0.05, alpha: 1)
EdgeBack101.install(on: self, page: "store-legal19") { [weak self] in
self?.dismiss(animated: true)
}
let title = UILabel()
title.text = page.title
title.font = .systemFont(ofSize: 28, weight:.bold)
title.textColor = .white
title.translatesAutoresizingMaskIntoConstraints = false
let close = UIButton(type:.system)
close.setImage(UIImage(systemName: "xmark.circle.fill",
withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)),
for:.normal)
close.tintColor = UIColor.white.withAlphaComponent(0.5)
close.translatesAutoresizingMaskIntoConstraints = false
close.addTarget(self, action: #selector(closeTapped),
for:.touchUpInside)
let text = UITextView()
text.isEditable = false
text.backgroundColor = .clear
text.textColor = UIColor.white.withAlphaComponent(0.85)
text.font = .systemFont(ofSize: 14)
text.text = page.body
text.translatesAutoresizingMaskIntoConstraints = false
text.contentInset = UIEdgeInsets(top: 4, left: 4, bottom: 32, right: 4)
view.addSubview(title); view.addSubview(close); view.addSubview(text)
NSLayoutConstraint.activate([
title.leadingAnchor.constraint(equalTo: view.leadingAnchor,
constant: 20),
title.topAnchor.constraint(
equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
close.trailingAnchor.constraint(equalTo: view.trailingAnchor,
constant: -16),
close.centerYAnchor.constraint(equalTo: title.centerYAnchor),
close.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
text.leadingAnchor.constraint(equalTo: view.leadingAnchor,
constant: 16),
text.trailingAnchor.constraint(equalTo: view.trailingAnchor,
constant: -16),
text.topAnchor.constraint(equalTo: title.bottomAnchor,
constant: 10),
text.bottomAnchor.constraint(
equalTo: view.safeAreaLayoutGuide.bottomAnchor),
])
Breadcrumbs.log("store.legal19 open page=\(page.title)")
}

@objc private func closeTapped() { dismiss(animated: true)}
}

enum StoreLegalText {

static let privacy = """
Virelai 隐私政策

Virelai 是一款本地优先的音乐播放器。我们不运营账号系统，不收集、不出售你的个人数据。

一、只留在你设备上的数据
本地导入的音乐文件、音乐日记、播放记录、听歌统计、偏好设置与歌词缓存，全部保存在你的设备上，不会上传到我们的服务器（我们没有这样的服务器）。

二、Apple Music
经你授权后，Virelai 通过 Apple 的 MusicKit 读取你的 Apple Music 资料库（专辑与歌单封面铺上墙面），并通过系统播放器播放。资料库内容不上传、不转存；封面仅作性能性临时缓存。授权可随时在系统设置中撤销。

三、歌词（设备直连，可关停）
Apple Music 不提供歌词接口。播放时，Virelai 优先使用你本地导入的歌词文件（伴随.lrc 文件与内嵌歌词）；没有本地歌词时，设备会直连第三方歌词服务 LRCLIB（lrclib.net），只发送歌名、歌手、专辑与时长用于匹配，不带账号、Cookie 或任何用户标识，结果只缓存在本机。你可以在「设置 → 特效 → 在线歌词」随时关停此直连，关停后只用本地歌词。

四、AI 宠物接口（预留声明）
后续版本计划提供 AI 宠物接口：由你自带第三方 AI 服务的 API 密钥与人格设定，对话内容将直接发送到你所选的服务商，密钥只保存在设备钥匙串中，不经我们的服务器。该功能上线前，本声明会随版本更新；未上线前不产生任何相关数据传输。

五、权限用途
媒体库：读取 Apple Music 资料库并播放。相册（仅添加）：把你打印的日记页存进相册。Face ID：解锁音乐日记本。本地网络：连接你自己的音乐服务器（如有）。所有权限均可拒绝，拒绝后对应功能不可用，其余功能不受影响。

六、儿童与变更
本应用不面向 13 岁以下儿童收集数据。隐私政策如有变更，会在本页更新并随版本说明告知。
"""

static let credits = """
致谢与署名

Virelai 基于 Folia 的 iOS 全原生重制，感谢开源社区。

圣诞小镇 3D 模型署名（CC-BY，许可证：creativecommons.org/licenses/by/3.0 与 /by/4.0；模型经缩放、摆位与材质调整后使用）：
· Christmas Cabin © Jakers_H（poly.pizza），CC-BY 3.0
· Lamp Post © Poly by Google，CC-BY 3.0
· Christmas Bauble © Justin Randall，CC-BY 3.0
· Pinecone / Candy Cane © Poly by Google，CC-BY 3.0
· AngelStatue © Zsky（poly.pizza），CC-BY 3.0
· Cartoon People（9 位镇民）by vinish.dev（vinish.dev/free-3d-models），CC BY 4.0
· Reindeer / Sleigh by vinish.dev，CC BY 4.0

CC0 模型（无署名义务，仍致谢）：
· Fantasy Inn / Market Stand / Fence / Present / Bench / Car / Bell Tower / Snow Pine / Bell：Quaternius（poly.pizza），CC0
· Mailbox：CreativeTrio，CC0
· Santa Claus：Grab3D，CC0

字体（SIL OFL 1.1，全文见开源许可证页）：
马善政、志莽行书、龙藏体、刘建毛草、霞鹜文楷（LXGW WenKai）、Caveat、Dancing Script。

表情贴纸：Microsoft Fluent Emoji（MIT）。
3D 引擎：three.js（MIT）。
"""

static let licenses = """
开源许可证

本应用包含以下开源组件，许可证全文附后。


MaShanZheng（Copyright 2018 The MaShanZheng Project Authors）、ZhiMangXing（Copyright 2018 The ZhiMangXing Project Authors）、LongCang（Copyright 2018 The LongCang Project Authors）、LiuJianMaoCao（Copyright 2018 The Liu Jian Mao Cao Project Authors）、LXGW WenKai（Copyright 2021-2026 LXGW，保留名「霞鹜/LXGW」）、Caveat（Copyright 2014 The Caveat Project Authors）、Dancing Script（Copyright 2016 The Dancing Script Project Authors，保留名 "Dancing Script"）。

SIL OPEN FONT LICENSE Version 1.1
PREAMBLE: The goals of the Open Font License (OFL) are to stimulate worldwide development of collaborative font projects, to support the font creation efforts of academic and linguistic communities, and to provide a free and open framework in which fonts may be shared and improved in partnership with others. The OFL allows the licensed fonts to be used, studied, modified and redistributed freely as long as they are not sold by themselves. The fonts, including any derivative works, can be bundled, embedded, redistributed and/or sold with any software provided that any reserved names are not used by derivative works. The fonts and derivatives, however, cannot be released under any other type of license. The requirement for fonts to remain under this license does not apply to any document created using the fonts or their derivatives.
DEFINITIONS: "Font Software" refers to the set of files released by the Copyright Holder(s) under this license and clearly marked as such. This may include source files, build scripts and documentation. "Reserved Font Name" refers to any names specified as such after the copyright statement(s). "Original Version" refers to the collection of Font Software components as distributed by the Copyright Holder(s). "Modified Version" refers to any derivative made by adding to, deleting, or substituting — in part or in whole — any of the components of the Original Version, by changing formats or by porting the Font Software to a new environment. "Author" refers to any designer, engineer, programmer, technical writer or other person who contributed to the Font Software.
PERMISSION & CONDITIONS: Permission is hereby granted, free of charge, to any person obtaining a copy of the Font Software, to use, study, copy, merge, embed, modify, redistribute, and sell modified and unmodified copies of the Font Software, subject to the following conditions: 1) Neither the Font Software nor any of its individual components, in Original or Modified Versions, may be sold by itself. 2) Original or Modified Versions of the Font Software may be bundled, redistributed and/or sold with any software, provided that each copy contains the above copyright notice and this license. These can be included either as stand-alone text files, human-readable headers or in the appropriate machine-readable metadata fields within text or binary files as long as those fields can be easily viewed by the user. 3) No Modified Version of the Font Software may use the Reserved Font Name(s) unless explicit written permission is granted by the corresponding Copyright Holder. This restriction only applies to the primary font name as presented to the users. 4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font Software shall not be used to promote, endorse or advertise any Modified Version, except to acknowledge the contribution(s) of the Copyright Holder(s) and the Author(s) or with their explicit written permission. 5) The Font Software, modified or unmodified, in part or in whole, must be distributed entirely under this license, and must not be distributed under any other license. The requirement for fonts to remain under this license does not apply to any document created using the Font Software.
TERMINATION: This license becomes null and void if any of the above conditions are not met.
DISCLAIMER: THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHTS. IN NO EVENT SHALL THE COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE USE OR INABILITY TO USE THE FONT SOFTWARE.


react / react-dom（Copyright Meta Platforms, Inc. and affiliates）、pixi.js（Copyright © 2013-2023 Mathew Groves, Chad Engler）、i18next、react-i18next、zustand、tailwindcss、framer-motion、animejs、twgl.js、blueimp-md5、fflate、react-colorful、react-window、pinyin-pro、wanakana、pretext、three（Copyright © 2010-2024 three.js authors）、Microsoft Fluent Emoji（Copyright (c) Microsoft Corporation）、opencc-js（MIT+Apache-2.0）。

MIT License: Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


lucide-react / Lucide 图标（Copyright (c) Lucide Contributors）。

ISC License: Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted, provided that the above copyright notice and this permission notice appear in all copies. THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.


dexie、budoux、@paper-design/shaders-react。

Apache License, Version 2.0: Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0. Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License. 完整条款（含专利授权、再分发条件与免责声明）以 apache.org/licenses/LICENSE-2.0 公布文本为准；使用、复制与分发本组件须保留版权与归属声明、附许可证副本，修改过的文件须标注变更。


见「致谢与署名」页逐件列明。
"""
}
#endif
