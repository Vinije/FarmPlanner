local _, FP = ...

-- Renders a zone's world map art from client map tiles, either fitted inside a box ("fit")
-- or cropped as a dimmed, desaturated backdrop ("cover").
local MapArt = {}
FP.MapArt = MapArt

local function isSecretValue(value)
  return issecretvalue and issecretvalue(value)
end

-- Returns { width, height, tileW, tileH, textures = { fileId, ... } }, or nil if unavailable.
function MapArt.GetLayer(mapId)
  if not (C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) or not mapId then
    return nil
  end
  local okLayers, layers = pcall(C_Map.GetMapArtLayers, mapId)
  local layer = okLayers and layers and layers[1]
  if not layer or isSecretValue(layer.layerWidth) or (layer.layerWidth or 0) <= 0 then
    return nil
  end

  local okTextures, textures = pcall(C_Map.GetMapArtLayerTextures, mapId, 1)
  if not okTextures or type(textures) ~= "table" or #textures == 0 then
    return nil
  end

  return {
    width = layer.layerWidth,
    height = layer.layerHeight,
    tileW = layer.tileWidth,
    tileH = layer.tileHeight,
    textures = textures,
  }
end

-- Creates a clipped map art view inside parent.
-- mode: "fit" (entire map visible) or "cover" (fills box, cropped and desaturated).
function MapArt.Create(parent, mode, alpha)
  local view = {
    mode = mode or "fit",
    tiles = {},
    overlays = {},
  }

  local clipFrame = CreateFrame("Frame", nil, parent)
  clipFrame:SetClipsChildren(true)
  view.clip = clipFrame

  local mapFrame = CreateFrame("Frame", nil, clipFrame)
  mapFrame:SetClipsChildren(true)
  mapFrame:SetPoint("TOPLEFT")
  view.map = mapFrame

  function view:SetMap(mapId, boxWidth, boxHeight)
    local layer = MapArt.GetLayer(mapId)
    if not layer then
      self.mapId = nil
      for _, tile in ipairs(self.tiles) do tile:Hide() end
      return false
    end

    local scaleX, scaleY = boxWidth / layer.width, boxHeight / layer.height
    local scale = self.mode == "cover" and math.max(scaleX, scaleY) or math.min(scaleX, scaleY)
    local scaledW, scaledH = layer.width * scale, layer.height * scale

    mapFrame:SetSize(scaledW, scaledH)
    mapFrame:ClearAllPoints()
    mapFrame:SetPoint("TOPLEFT", clipFrame, "TOPLEFT", (boxWidth - scaledW) / 2, -(boxHeight - scaledH) / 2)

    local cols = math.ceil(layer.width / layer.tileW)
    for i, fileId in ipairs(layer.textures) do
      local tile = self.tiles[i]
      if not tile then
        tile = mapFrame:CreateTexture(nil, "ARTWORK")
        if alpha then tile:SetAlpha(alpha) end
        if self.mode == "cover" and tile.SetDesaturated then
          tile:SetDesaturated(true)
        end
        self.tiles[i] = tile
      end

      local col = (i - 1) % cols
      local row = math.floor((i - 1) / cols)
      tile:ClearAllPoints()
      tile:SetPoint("TOPLEFT", mapFrame, "TOPLEFT", col * layer.tileW * scale, -row * layer.tileH * scale)
      tile:SetSize(layer.tileW * scale + 0.5, layer.tileH * scale + 0.5)
      tile:SetTexture(fileId)
      tile:Show()
    end

    for i = #layer.textures + 1, #self.tiles do
      self.tiles[i]:Hide()
    end

    self:DrawExplored(mapId, layer, scale)
    self.mapId, self.w, self.h = mapId, scaledW, scaledH
    return true
  end

  function view:DrawExplored(mapId, _, scale)
    local usedCount = 0
    local ok, exploredList = false, nil
    if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then
      ok, exploredList = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapId)
    end

    if ok and type(exploredList) == "table" then
      for _, info in ipairs(exploredList) do
        local fileIds = info.fileDataIDs
        local texW, texH = info.textureWidth or 0, info.textureHeight or 0
        if type(fileIds) == "table" and texW > 0 and texH > 0 then
          local cols = math.ceil(texW / 256)
          for i, fileId in ipairs(fileIds) do
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            local pieceW = math.min(256, texW - col * 256)
            local pieceH = math.min(256, texH - row * 256)
            if pieceW > 0 and pieceH > 0 then
              usedCount = usedCount + 1
              local overlay = self.overlays[usedCount]
              if not overlay then
                overlay = mapFrame:CreateTexture(nil, "ARTWORK", nil, 1)
                if alpha then overlay:SetAlpha(alpha) end
                if self.mode == "cover" and overlay.SetDesaturated then
                  overlay:SetDesaturated(true)
                end
                self.overlays[usedCount] = overlay
              end

              local paddedW = pieceW < 256 and (2 ^ math.ceil(math.log(pieceW) / math.log(2))) or 256
              local paddedH = pieceH < 256 and (2 ^ math.ceil(math.log(pieceH) / math.log(2))) or 256
              overlay:ClearAllPoints()
              overlay:SetPoint(
                "TOPLEFT",
                mapFrame,
                "TOPLEFT",
                ((info.offsetX or 0) + col * 256) * scale,
                -((info.offsetY or 0) + row * 256) * scale
              )
              overlay:SetSize(pieceW * scale, pieceH * scale)
              overlay:SetTexCoord(0, pieceW / paddedW, 0, pieceH / paddedH)
              overlay:SetTexture(fileId)
              overlay:Show()
            end
          end
        end
      end
    end

    for i = usedCount + 1, #self.overlays do
      self.overlays[i]:Hide()
    end
  end

  function view:Hide()
    self.mapId = nil
    clipFrame:Hide()
  end

  function view:Show()
    clipFrame:Show()
  end

  return view
end
