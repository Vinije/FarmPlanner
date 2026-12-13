local ADDON, FP = ...

-- Draws a zone's world map art from the client's own map tiles, either as a preview that fits a box
-- or as a dimmed background that covers it.
local MA = {}
FP.MapArt = MA

local function secret(v)
  return issecretvalue and issecretvalue(v)
end

-- { width, height, tileW, tileH, textures = { fileId, ... } } or nil when the client has no art for the map.
function MA.GetLayer(mapId)
  if not (C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) or not mapId then return nil end
  local ok, layers = pcall(C_Map.GetMapArtLayers, mapId)
  local layer = ok and layers and layers[1]
  if not layer or secret(layer.layerWidth) or (layer.layerWidth or 0) <= 0 then return nil end
  local ok2, textures = pcall(C_Map.GetMapArtLayerTextures, mapId, 1)
  if not ok2 or type(textures) ~= "table" or #textures == 0 then return nil end
  return {
    width = layer.layerWidth, height = layer.layerHeight,
    tileW = layer.tileWidth, tileH = layer.tileHeight, textures = textures,
  }
end

-- mode "fit": the whole map inside the box; "cover": the box is filled, the map is cropped.
function MA.Create(parent, mode, alpha)
  local o = { mode = mode or "fit", tiles = {} }
  local clip = CreateFrame("Frame", nil, parent)
  clip:SetClipsChildren(true)
  o.clip = clip
  -- the map itself, as big as the layer scaled; children (area markers) use its size
  -- the last tile column and row stick out past the real map edge; cut them off, so that 0..1 is exactly the map
  local map = CreateFrame("Frame", nil, clip)
  map:SetClipsChildren(true)
  map:SetPoint("TOPLEFT")
  o.map = map

  function o:SetMap(mapId, boxW, boxH)
    local layer = MA.GetLayer(mapId)
    if not layer then
      self.mapId = nil
      for _, t in ipairs(self.tiles) do t:Hide() end
      return false
    end
    local sx, sy = boxW / layer.width, boxH / layer.height
    local s = self.mode == "cover" and math.max(sx, sy) or math.min(sx, sy)
    local w, h = layer.width * s, layer.height * s
    map:SetSize(w, h)
    map:ClearAllPoints()
    -- centred in the box
    map:SetPoint("TOPLEFT", clip, "TOPLEFT", (boxW - w) / 2, -(boxH - h) / 2)
    local cols = math.ceil(layer.width / layer.tileW)
    for i, file in ipairs(layer.textures) do
      local t = self.tiles[i]
      if not t then
        t = map:CreateTexture(nil, "ARTWORK")
        if alpha then t:SetAlpha(alpha) end
        if self.mode == "cover" and t.SetDesaturated then t:SetDesaturated(true) end   -- a dim, colourless backdrop
        self.tiles[i] = t
      end
      local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", map, "TOPLEFT", col * layer.tileW * s, -row * layer.tileH * s)
      t:SetSize(layer.tileW * s + 0.5, layer.tileH * s + 0.5)
      t:SetTexture(file)
      t:Show()
    end
    for i = #layer.textures + 1, #self.tiles do self.tiles[i]:Hide() end
    self.mapId, self.w, self.h = mapId, w, h
    return true
  end

  function o:Hide()
    self.mapId = nil
    clip:Hide()
  end
  function o:Show() clip:Show() end
  return o
end
