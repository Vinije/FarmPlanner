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
    self:DrawExplored(mapId, layer, s)
    self.mapId, self.w, self.h = mapId, w, h
    return true
  end

  -- The revealed parts of the map: on clients where the base tiles are blank, these overlays draw the explored areas.
  function o:DrawExplored(mapId, layer, s)
    self.overlays = self.overlays or {}
    local used = 0
    local ok, list = false, nil
    if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then
      ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapId)
    end
    if ok and type(list) == "table" then
      for _, info in ipairs(list) do
        local ids = info.fileDataIDs
        local tw, th = info.textureWidth or 0, info.textureHeight or 0
        if type(ids) == "table" and tw > 0 and th > 0 then
          local cols = math.ceil(tw / 256)
          for i, file in ipairs(ids) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            local pw, ph = math.min(256, tw - col * 256), math.min(256, th - row * 256)
            if pw > 0 and ph > 0 then
              used = used + 1
              local t = self.overlays[used]
              if not t then
                t = map:CreateTexture(nil, "ARTWORK", nil, 1)
                if alpha then t:SetAlpha(alpha) end
                if self.mode == "cover" and t.SetDesaturated then t:SetDesaturated(true) end
                self.overlays[used] = t
              end
              -- the files are padded to a power of two
              local fw, fh = 256, 256
              if pw < 256 then fw = 2 ^ math.ceil(math.log(pw) / math.log(2)) end
              if ph < 256 then fh = 2 ^ math.ceil(math.log(ph) / math.log(2)) end
              t:ClearAllPoints()
              t:SetPoint("TOPLEFT", map, "TOPLEFT", ((info.offsetX or 0) + col * 256) * s, -((info.offsetY or 0) + row * 256) * s)
              t:SetSize(pw * s, ph * s)
              t:SetTexCoord(0, pw / fw, 0, ph / fh)
              t:SetTexture(file)
              t:Show()
            end
          end
        end
      end
    end
    for i = used + 1, #self.overlays do self.overlays[i]:Hide() end
  end

  function o:Hide()
    self.mapId = nil
    clip:Hide()
  end
  function o:Show() clip:Show() end
  return o
end
