from PIL import Image
import math

def text_to_image(input_txt_file, output_image_file='output.png'):
    # Step 1: Read text from file
    with open(input_txt_file, 'r', encoding='utf-8') as file:
        text = file.read()

    # Step 2: Convert text to bytes
    data = text.encode('utf-8')
    size = math.ceil(math.sqrt(len(data) / 3))

    # Step 3: Create image and fill with RGB values from bytes
    image = Image.new('RGB', (size, size), color=(0, 0, 0))
    pixels = image.load()

    i = 0
    for y in range(size):
        for x in range(size):
            if i < len(data):
                r = data[i] if i < len(data) else 0
                g = data[i+1] if i+1 < len(data) else 0
                b = data[i+2] if i+2 < len(data) else 0
                pixels[x, y] = (r, g, b)
                i += 3

    image.save(output_image_file)
    print(f"Text from '{input_txt_file}' encoded into '{output_image_file}'")

def image_to_text(image_file='output.png'):
    image = Image.open(image_file)
    pixels = image.load()
    data = []

    for y in range(image.height):
        for x in range(image.width):
            r, g, b = pixels[x, y]
            data.extend([r, g, b])

    # Remove trailing null bytes and decode
    return bytes(data).rstrip(b'\x00').decode('utf-8')

#text_to_image("map_gen.lua")
image_to_text()
