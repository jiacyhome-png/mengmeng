-- 小小启蒙家 — 资源路径配置（单一入口）。
-- 由 main.lua 初始化时调用 Paths.setRoot(插件目录)，资源加载器（icons / audio）
-- 在未显式 setDir 时默认从这里取路径；测试可各自 setDir 覆盖。
--
-- 设计目的：收敛原先散落在 main.lua 的 Icons.setDir / Audio.setDir 隐式全局配置。

local Paths = {}

Paths._root = nil

function Paths.setRoot(root)
    Paths._root = root
end

function Paths.root()
    return Paths._root
end

function Paths.images()
    return Paths._root and (Paths._root .. "/images") or nil
end

function Paths.audio()
    return Paths._root and (Paths._root .. "/audio") or nil
end

return Paths
