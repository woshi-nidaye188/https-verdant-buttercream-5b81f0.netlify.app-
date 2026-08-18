import sys
import os

# 尝试导入依赖
try:
    from PIL import Image
    import numpy as np
    print("DEPENDENCIES_OK")
except ImportError as e:
    print(f"DEPENDENCIES_MISSING: {e}")
    sys.exit(1)

def remove_white_background_and_crop(img_array, bbox):
    """裁剪区域并移除白色背景，返回透明背景的图像"""
    x1, y1, x2, y2 = bbox
    cropped = img_array[y1:y2, x1:x2]
    
    # 创建RGBA图像
    h, w = cropped.shape[:2]
    result = np.zeros((h, w, 4), dtype=np.uint8)
    
    # 判断白色背景 (接近白色的像素设为透明)
    # RGB三个通道都大于240则认为是白色背景
    white_mask = (cropped[:, :, 0] > 240) & (cropped[:, :, 1] > 240) & (cropped[:, :, 2] > 240)
    
    # 非白色区域保留颜色和不透明
    result[~white_mask, 0:3] = cropped[~white_mask, 0:3]
    result[~white_mask, 3] = 255  # alpha通道不透明
    
    # 白色区域设为完全透明
    result[white_mask, 3] = 0
    
    # 进一步剪裁掉多余的透明边框
    alpha = result[:, :, 3]
    coords = np.argwhere(alpha > 0)
    if len(coords) == 0:
        return Image.fromarray(result)
    
    y_min, x_min = coords.min(axis=0)
    y_max, x_max = coords.max(axis=0)
    cropped_result = result[y_min:y_max+1, x_min:x_max+1]
    
    return Image.fromarray(cropped_result)

def main():
    script_dir = os.path.dirname(os.path.abspath(__file__))
    
    # 查找原始图片
    input_name = None
    for candidate in ["线条小狗.png", "小狗原图.png", "dogs_original.png", "original.png"]:
        path = os.path.join(script_dir, candidate)
        if os.path.exists(path):
            input_name = candidate
            break
    
    if input_name is None:
        # 尝试查找任意png/jpg中包含小狗或dog的
        for f in os.listdir(script_dir):
            lower = f.lower()
            if lower.endswith((".png", ".jpg", ".jpeg")):
                if "狗" in f or "dog" in lower or "线条" in f or f.startswith("原始"):
                    input_name = f
                    break
    
    if input_name is None:
        print(f"NO_INPUT_IMAGE_FOUND in {script_dir}")
        print("Files in dir: " + ", ".join(os.listdir(script_dir)))
        sys.exit(2)
    
    input_path = os.path.join(script_dir, input_name)
    print(f"Processing: {input_path}")
    
    img = Image.open(input_path).convert("RGB")
    img_array = np.array(img)
    W, H = img.size
    
    print(f"Image size: {W}x{H}")
    
    # 基于典型布局自动估算4只小狗的位置
    # 图片分为4个象限，每只狗一个象限
    # 给一些边距让狗完整
    margin = 20
    half_w = W // 2
    half_h = H // 2
    
    # 每个象限中的边界框，留一点边距用于定位
    boxes = {
        "dog1_white_lying":  (margin, margin, half_w - margin, half_h - margin),        # 左上
        "dog2_brown_lying":  (half_w + margin, margin, W - margin, half_h - margin),    # 右上
        "dog3_white_dancing":(margin, half_h + margin, half_w - margin, H - margin),    # 左下
        "dog4_brown_dancing":(half_w + margin, half_h + margin, W - margin, H - margin) # 右下
    }
    
    saved_files = []
    for name, bbox in boxes.items():
        out_img = remove_white_background_and_crop(img_array, bbox)
        out_path = os.path.join(script_dir, f"{name}.png")
        out_img.save(out_path, "PNG")
        print(f"Saved: {out_path} ({out_img.size[0]}x{out_img.size[1]})")
        saved_files.append(out_path)
    
    print("ALL_DONE")
    print(f"Output files: {saved_files}")

if __name__ == "__main__":
    main()
