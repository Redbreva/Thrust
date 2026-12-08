// Ported verbatim from James Randall's MIT-licensed ts-thrust (`src/levels.ts`)
// derived from Kieran Connell's 6502 disassembly of Jeremy C. Smith's 1986 BBC Micro Thrust.

import Foundation

public enum LevelLibrary {
    public static let all: [LevelDef] = [
        // Level 0
        LevelDef(
            name: "Level 0",
            terrainColor: .red,
            objectColor: .green,
            spawnPoints: [
                SpawnPoint(midpointX: 112, midpointY: 401, windowX: 86, windowY: 292),
            ],
            polygons: [
                // Left terrain wall
                [
                    0, 425, 85, 425, 100, 440, 121, 441,
                    133, 453, 158, 454, 158, 600, 0, 600,
                ],
                // Right terrain wall
                [
                    256, 425, 182, 425, 173, 434, 158, 435,
                    158, 600, 256, 600,
                ],
            ],
            turrets: [
                TurretSpawn(x: 125, y: 443, direction: .upRight, gunParam: 0x1E),
            ],
            powerPlant: Vec2(160, 427),
            podPedestal: Vec2(143, 445),
            fuel: [
                Vec2(110, 435),
            ],
            switches: [],
            doorConfig: nil
        ),
        // Level 1
        LevelDef(
            name: "Level 1",
            terrainColor: .green,
            objectColor: .red,
            spawnPoints: [
                SpawnPoint(midpointX: 112, midpointY: 401, windowX: 86, windowY: 292),
            ],
            polygons: [
                // Left terrain wall
                [
                    0, 429, 74, 429, 85, 440, 110, 441,
                    133, 464, 133, 518, 110, 541, 110, 561,
                    125, 576, 145, 577, 145, 750, 0, 750,
                ],
                // Right terrain wall
                [
                    256, 429, 179, 429, 152, 456, 152, 514,
                    169, 531, 169, 552, 145, 576, 145, 750,
                    256, 750,
                ],
            ],
            turrets: [
                TurretSpawn(x: 116, y: 532, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 158, y: 522, direction: .downLeft, gunParam: 0x0F),
            ],
            powerPlant: Vec2(100, 433),
            podPedestal: Vec2(127, 568),
            fuel: [
                Vec2(139, 571),
            ],
            switches: [],
            doorConfig: nil
        ),
        // Level 2
        LevelDef(
            name: "Level 2",
            terrainColor: .cyan,
            objectColor: .green,
            spawnPoints: [
                SpawnPoint(midpointX: 112, midpointY: 401, windowX: 86, windowY: 292),
                SpawnPoint(midpointX: 138, midpointY: 557, windowX: 111, windowY: 426),
                SpawnPoint(midpointX: 76, midpointY: 662, windowX: 50, windowY: 547),
            ],
            polygons: [
                // Left terrain wall
                [
                    0, 439, 135, 439, 135, 519, 125, 529,
                    125, 579, 95, 580, 85, 590, 85, 620,
                    70, 621, 60, 631, 60, 716, 70, 726,
                    91, 727, 91, 900, 0, 900,
                ],
                // Right terrain wall
                [
                    256, 439, 179, 439, 179, 458, 156, 459,
                    156, 519, 180, 520, 180, 540, 170, 550,
                    150, 551, 150, 611, 120, 612, 120, 662,
                    100, 663, 91, 672, 91, 900, 256, 900,
                ],
            ],
            turrets: [
                TurretSpawn(x: 93, y: 663, direction: .upLeft, gunParam: 0x1B),
                TurretSpawn(x: 62, y: 626, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 88, y: 584, direction: .downRight, gunParam: 0x0A),
                TurretSpawn(x: 171, y: 542, direction: .upLeft, gunParam: 0x16),
                TurretSpawn(x: 129, y: 522, direction: .downRight, gunParam: 0x04),
            ],
            powerPlant: Vec2(164, 451),
            podPedestal: Vec2(78, 718),
            fuel: [
                Vec2(120, 433),
                Vec2(151, 545),
                Vec2(157, 545),
                Vec2(163, 545),
                Vec2(125, 606),
                Vec2(103, 657),
            ],
            switches: [],
            doorConfig: nil
        ),
        // Level 3
        LevelDef(
            name: "Level 3",
            terrainColor: .green,
            objectColor: .magenta,
            spawnPoints: [
                SpawnPoint(midpointX: 112, midpointY: 401, windowX: 86, windowY: 292),
                SpawnPoint(midpointX: 127, midpointY: 486, windowX: 87, windowY: 352),
                SpawnPoint(midpointX: 165, midpointY: 586, windowX: 118, windowY: 472),
            ],
            polygons: [
                // Left terrain wall
                [
                    0, 414, 90, 414, 109, 433, 126, 434,
                    126, 455, 88, 493, 88, 513, 98, 523,
                    98, 529, 78, 549, 78, 583, 103, 584,
                    123, 604, 156, 605, 156, 643, 128, 671,
                    128, 707, 138, 717, 138, 1150, 0, 1150,
                ],
                // Right terrain wall
                [
                    256, 414, 140, 414, 140, 517, 110, 518,
                    110, 536, 134, 560, 174, 561, 174, 693,
                    150, 717, 150, 737, 138, 738, 138, 1150,
                    256, 1150,
                ],
            ],
            turrets: [
                TurretSpawn(x: 114, y: 464, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 90, y: 513, direction: .upRight, gunParam: 0x06),
                TurretSpawn(x: 90, y: 534, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 120, y: 548, direction: .downLeft, gunParam: 0x12),
                TurretSpawn(x: 109, y: 588, direction: .upRight, gunParam: 0x1F),
                TurretSpawn(x: 138, y: 658, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 162, y: 698, direction: .upLeft, gunParam: 0x1E),
            ],
            powerPlant: Vec2(91, 576),
            podPedestal: Vec2(142, 729),
            fuel: [
                Vec2(146, 599),
            ],
            switches: [
                SwitchSpawn(x: 172, y: 593, direction: .left),
                SwitchSpawn(x: 172, y: 647, direction: .left),
            ],
            doorConfig: DoorConfig(type: .slide, worldY: 617, threshold: 16, scanlines: 13, closedX: 174, openX: 158, innerX: 156)
        ),
        // Level 4
        LevelDef(
            name: "Level 4",
            terrainColor: .red,
            objectColor: .magenta,
            spawnPoints: [
                SpawnPoint(midpointX: 112, midpointY: 401, windowX: 86, windowY: 292),
                SpawnPoint(midpointX: 127, midpointY: 616, windowX: 88, windowY: 494),
                SpawnPoint(midpointX: 111, midpointY: 732, windowX: 67, windowY: 614),
                SpawnPoint(midpointX: 133, midpointY: 789, windowX: 100, windowY: 671),
            ],
            polygons: [
                // Left terrain wall
                [
                    0, 419, 88, 419, 109, 440, 109, 462,
                    132, 463, 132, 519, 122, 520, 110, 532,
                    110, 560, 120, 561, 120, 601, 100, 621,
                    80, 622, 80, 708, 100, 728, 100, 742,
                    90, 743, 90, 771, 102, 783, 120, 784,
                    120, 814, 132, 826, 152, 827, 152, 909,
                    160, 917, 170, 918, 170, 1050, 0, 1050,
                ],
                // Right terrain wall
                [
                    256, 419, 146, 419, 146, 519, 160, 520,
                    170, 530, 170, 560, 134, 561, 134, 601,
                    142, 602, 142, 642, 132, 652, 98, 653,
                    98, 687, 130, 719, 130, 763, 140, 764,
                    150, 774, 150, 796, 166, 797, 166, 859,
                    182, 875, 182, 905, 170, 917, 170, 1050,
                    256, 1050,
                ],
            ],
            turrets: [
                TurretSpawn(x: 114, y: 525, direction: .downRight, gunParam: 0x05),
                TurretSpawn(x: 162, y: 524, direction: .downLeft, gunParam: 0x14),
                TurretSpawn(x: 134, y: 643, direction: .upLeft, gunParam: 0x1A),
                TurretSpawn(x: 93, y: 772, direction: .upRight, gunParam: 0x02),
                TurretSpawn(x: 142, y: 768, direction: .downLeft, gunParam: 0x12),
                TurretSpawn(x: 123, y: 815, direction: .upRight, gunParam: 0x1E),
                TurretSpawn(x: 172, y: 867, direction: .downLeft, gunParam: 0x19),
            ],
            powerPlant: Vec2(143, 553),
            podPedestal: Vec2(162, 909),
            fuel: [
                Vec2(124, 457),
                Vec2(154, 555),
                Vec2(160, 555),
                Vec2(104, 647),
                Vec2(105, 778),
                Vec2(111, 778),
                Vec2(137, 821),
                Vec2(143, 821),
            ],
            switches: [
                SwitchSpawn(x: 164, y: 805, direction: .left),
                SwitchSpawn(x: 152, y: 885, direction: .right),
            ],
            doorConfig: DoorConfig(type: .step, worldY: 835, threshold: 21, scanlines: 21, closedX: 166, openX: 152, innerX: 152)
        ),
        // Level 5
        LevelDef(
            name: "Level 5",
            terrainColor: .magenta,
            objectColor: .cyan,
            spawnPoints: [
                SpawnPoint(midpointX: 112, midpointY: 401, windowX: 86, windowY: 292),
                SpawnPoint(midpointX: 166, midpointY: 587, windowX: 140, windowY: 472),
                SpawnPoint(midpointX: 158, midpointY: 724, windowX: 130, windowY: 602),
                SpawnPoint(midpointX: 139, midpointY: 810, windowX: 110, windowY: 692),
                SpawnPoint(midpointX: 178, midpointY: 920, windowX: 135, windowY: 795),
            ],
            polygons: [
                // Left terrain wall
                [
                    0, 381, 77, 381, 77, 443, 100, 444,
                    180, 524, 180, 564, 160, 565, 150, 575,
                    150, 737, 133, 738, 133, 792, 120, 805,
                    120, 825, 174, 879, 174, 893, 161, 906,
                    161, 937, 151, 947, 151, 1004, 162, 1005,
                    162, 1200, 0, 1200,
                ],
                // Right terrain wall
                [
                    256, 381, 182, 381, 139, 424, 139, 444,
                    194, 499, 194, 564, 214, 584, 214, 604,
                    189, 605, 161, 633, 161, 667, 179, 685,
                    179, 705, 169, 715, 169, 765, 148, 766,
                    148, 805, 192, 849, 192, 879, 199, 886,
                    192, 893, 192, 949, 164, 977, 164, 1012,
                    177, 1013, 177, 1035, 162, 1036, 162, 1200,
                    256, 1200,
                ],
            ],
            turrets: [
                TurretSpawn(x: 175, y: 959, direction: .upLeft, gunParam: 0x1A),
                TurretSpawn(x: 155, y: 940, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 162, y: 902, direction: .downRight, gunParam: 0x09),
                TurretSpawn(x: 155, y: 814, direction: .downLeft, gunParam: 0x12),
                TurretSpawn(x: 123, y: 799, direction: .downRight, gunParam: 0x06),
                TurretSpawn(x: 172, y: 705, direction: .upLeft, gunParam: 0x16),
                TurretSpawn(x: 172, y: 680, direction: .downLeft, gunParam: 0x12),
                TurretSpawn(x: 172, y: 615, direction: .upLeft, gunParam: 0x1B),
                TurretSpawn(x: 202, y: 574, direction: .downLeft, gunParam: 0x12),
                TurretSpawn(x: 153, y: 569, direction: .downRight, gunParam: 0x05),
                TurretSpawn(x: 153, y: 460, direction: .downLeft, gunParam: 0x0E),
            ],
            powerPlant: Vec2(169, 1028),
            podPedestal: Vec2(154, 996),
            fuel: [
                Vec2(154, 760),
                Vec2(193, 599),
            ],
            switches: [
                SwitchSpawn(x: 161, y: 920, direction: .right),
                SwitchSpawn(x: 190, y: 861, direction: .left),
            ],
            doorConfig: DoorConfig(type: .chevron, worldY: 880, threshold: 18, scanlines: 15, closedX: 192, openX: 174, innerX: 174)
        ),
    ]
}
