import os

SRC = os.path.expanduser(os.environ.get("CAR_SRC", "~/ssd/battle/cars/src"))
TYRE_TEXT = ("RB1c_Tire_1k_baseColor", "ring", (0.415, 0.587, 0.279, 0.396))

KIT_RULES = [
    ("Numberplate|NP_", "", "PLATE", 1.0),
    ("Brakelight|Taillight|Backlight", "", "TAIL", 2.4),
    ("", "Transperent", "WINDOW", 0.5),
    ("Headlight", "UCB_Lights", "HEAD", 2.6),
    ("Blinker|Reverse", "", "LENS", 2.0),
    ("", "Bodymat|_Body$", "PAINT", 1.0),
    ("Caliper", "", "SRC", 0.7),
    ("", "RB1c", "WHEEL", 1.0),
    ("Interior|Steering", "", "INSIDE", 0.4),
    ("Suspension", "", "UNDER", 0.25),
    ("_Bottom_|_inner|_Inner", "", "UNDER", 0.45),
    ("Bumper|Spoiler|Exhaust|Trim", "UCB_BOTTOM", "BLACK", 1.4),
    ("", "UCB_BOTTOM", "UNDER", 0.8),
]


def kit(folder, length, **extra):
    base = {
        "src": f"{SRC}/{folder}/scene.gltf",
        "yaw": -90,
        "length": length,
        "drop": r"Badges|Headlights?_Glass|Headlights_Secondary_Glass",
        "wheels": r"WheelS?Stock_|WheelsStock_",
        "rules": KIT_RULES,
        "texfix": [TYRE_TEXT],
        "rim_metal": 0.5,
    }
    base.update(extra)

    return base


CARS = {
    "swift": kit("swift", 4.50),
    "marauder": kit("marauder", 4.70, colors=[(r"Exterminator00_Body$", (0.06, 0.36, 0.23))], paint_metal=0.28),
    "cheetah": kit("cheetah", 4.49),
    "volt": {
        "src": f"{SRC}/volt/scene.gltf",
        "yaw": 180,
        "length": 4.10,
        "drop": r"fiat_90s_logo|r_logo|Engine_bay|headlights_Glass Clear|Door_Glass Clear",
        "wheels": r"^(tire\d*_|rim\d*_)",
        "colors": [(r"Carpaint_Flakes", (0.07, 0.36, 0.74))],
        "texfix": [("Material_924_baseColor", "box", (0.43, 0.48, 0.58, 0.53)), ("Material_1098_baseColor", "box", (0.39, 0.77, 0.53, 0.85)), ("Material_1161_baseColor", "box", (0.06, 0.07, 0.94, 0.28))],
        "rim_metal": 0.55,
        "rules": [
            ("^Box001", "", "BLACK", 0.8),
            ("headlights", "Glass.Green|Aluminium", "HEAD", 2.6),
            ("taillights", "", "TAIL", 2.6),
            ("", "Material.713", "LENS", 2.2),
            ("", "Material.(701|725|689)", "LENS", 2.0),
            ("", "Glass.Mirror", "CHROME", 1.0),
            ("", "Glass.Clear|Material.1149", "GLASS", 0.4),
            ("", "Carpaint", "PAINT", 1.0),
            ("seats", "Aluminium", "CHROME", 0.6),
            ("", "Aluminium", "CHROME", 1.0),
            ("^tire", "", "RUBBER", 1.0),
            ("^rim", "", "WHEEL", 1.2),
            ("", "Material.677", "BLACK", 1.4),
            ("", "Material.(1097|1098|1110|1161|1174|922|924|1123|819|921|1059)", "INSIDE", 0.7),
            ("underside", "", "UNDER", 0.2),
            ("", "Material.185", "UNDER", 0.5),
            ("", "Acrylic", "BLACK", 0.9),
        ],
    },
    "apex": {
        "src": f"{SRC}/apex/scene.gltf",
        "yaw": 0,
        "length": 4.50,
        "drop": r"object_glass|object\.015",
        "wheels": r"^wheel\.",
        "colors": [(r"material_17", (0.88, 0.88, 0.86))],
        "paint_metal": 0.1,
        "rim_metal": 0.4,
        "rules": [
            ("^cal", "", "SRC", 0.8),
            ("", "^material_17$", "PAINT", 1.0),
            ("", "^material$", "WINDOW", 0.7),
            ("", "^grills$", "BLACK", 1.2),
            ("^wheel", "^material_5$", "WHEEL", 1.2),
            ("", "^material_5$", "CARBON", 0.8),
            ("", "^flack$", "BLACK", 0.6),
            ("", "^material_11$|^emit$|^Material.011$", "HEAD", 2.6),
            ("", "^refl$", "CHROME", 1.0),
            ("", "^material_8$|^material_7$", "CHROME", 1.2),
            ("", "^remit$|^Material.00(7|8)$", "TAIL", 2.6),
            ("", "^Material.01(3|4)$", "WHEEL", 1.0),
        ],
    },
    "arrow": {
        "src": os.path.expanduser("~/.cache/df-patches/vehreal/dl/w1/scene.gltf"),
        "yaw": 180,
        "length": 4.64,
        "drop": r"^f_logo",
        "drop_mats": r"^Material.(425|1041)$",
        "wheels": r"^(tire\d*_|rim\d*_|brake_disc\d*_)",
        "budget": 30000,
        "rim_metal": 0.45,
        "texfix": [
            ("Material_1192_baseColor", "ring", (0.5, 0.5, 0.36, 0.5)),
            ("Material_1180_baseColor", "box", (0.2, 0.2, 0.8, 0.8)),
            ("Material_1612_baseColor", "box", (0.1, 0.2, 0.9, 0.7)),
            ("Material_1559_baseColor", "box", (0.55, 0.7, 0.97, 0.92)),
            ("Material_1625_baseColor", "box", (0.55, 0.7, 0.97, 0.92)),
            ("Material_1337_baseColor", "box", (0.06, 0.04, 0.94, 0.96)),
        ],
        "rules": [
            ("", "^Material.1028$", "PLATE", 1.4),
            ("", "^Material.631$", "HEAD", 3.0),
            ("headlights", "", "BLACK", 1.6),
            ("", "^Material.1015$", "TAIL", 3.0),
            ("Diffuser", "^Material.(937|1016|1028)$", "TAIL", 2.0),
            ("", "Carpaint", "PAINT", 1.0),
            ("", "Glass.Smoked", "WINDOW", 0.5),
            ("", "Glass.Mirror", "CHROME", 1.0),
            ("^(tire|rim|brake_disc)", "", "WHEEL", 1.0),
            ("interior|seats|Steering", "", "INSIDE", 0.35),
            ("underside", "", "UNDER", 0.25),
            ("", "^brake|^Material.1207$", "SRC", 0.7),
            ("", "^silver$", "CHROME", 0.7),
            ("", "Acrylic|^black", "BLACK", 0.8),
            ("", "^Material.1244$|^Material.770$", "CHROME", 0.9),
        ],
    },
}
