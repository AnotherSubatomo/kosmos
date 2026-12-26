
--!strict
--!optimize 2
--!native

if _G.ROBLOX then
	const Asset = game:GetService 'AssetService'
	const TextureContent = Content.fromAssetId(14210706279)

	const Image = Asset:CreateEditableImageAsync(TextureContent)
	const ImageSize = Image.Size
	const ImageData = Image:ReadPixelsBuffer(Vector2.zero, ImageSize)
	Image:Destroy()

	return {
		width = ImageSize.X,
		height = ImageSize.Y,
		data = ImageData
	}
else
	return require('./default')
end