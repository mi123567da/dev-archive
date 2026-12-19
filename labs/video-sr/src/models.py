# -*- coding: utf-8 -*-
"""
深度学习超分辨率神经网络模型定义：
1. SRCNN: 经典三层预上采样超分辨率卷积网络 (Dong et al., CVPR 2014 / TPAMI 2016)
2. ResSRCNN: 引入局部残差块与全局跳跃连接的改进残差超分网络
3. ESPCN: 基于亚像素卷积 (PixelShuffle) 的高效后上采样实时超分网络 (Shi et al., CVPR 2016)
"""
import torch
import torch.nn as nn
import torch.nn.functional as F


class SRCNN(nn.Module):
    """经典 9-1-5 三层超分辨率卷积神经网络（输入为预上采样的 Y 通道）。"""

    def __init__(self, num_channels=1):
        super().__init__()
        self.conv1 = nn.Conv2d(num_channels, 64, kernel_size=9, padding=4)
        self.relu1 = nn.ReLU(inplace=True)
        self.conv2 = nn.Conv2d(64, 32, kernel_size=1, padding=0)
        self.relu2 = nn.ReLU(inplace=True)
        self.conv3 = nn.Conv2d(32, num_channels, kernel_size=5, padding=2)

    def forward(self, x):
        feat = self.relu1(self.conv1(x))
        mapped = self.relu2(self.conv2(feat))
        return self.conv3(mapped)


class _ResidualBlock(nn.Module):
    """轻量级残差模块（3x3 卷积 + ReLU + 3x3 卷积）。"""

    def __init__(self, channels=64):
        super().__init__()
        self.conv1 = nn.Conv2d(channels, channels, kernel_size=3, padding=1)
        self.relu = nn.ReLU(inplace=True)
        self.conv2 = nn.Conv2d(channels, channels, kernel_size=3, padding=1)

    def forward(self, x):
        return x + self.conv2(self.relu(self.conv1(x)))


class ResSRCNN(nn.Module):
    """改进的残差超分网络：显式学习高频残差，兼顾局部感受野与梯度的稳定传播。"""

    def __init__(self, num_channels=1, num_features=64, num_blocks=2):
        super().__init__()
        self.head = nn.Sequential(
            nn.Conv2d(num_channels, num_features, kernel_size=3, padding=1),
            nn.ReLU(inplace=True),
        )
        self.body = nn.Sequential(*[_ResidualBlock(num_features) for _ in range(num_blocks)])
        self.tail = nn.Sequential(
            nn.Conv2d(num_features, 32, kernel_size=1, padding=0),
            nn.ReLU(inplace=True),
            nn.Conv2d(32, num_channels, kernel_size=5, padding=2),
        )

    def forward(self, x):
        feat = self.head(x)
        res = self.body(feat) + feat
        return x + self.tail(res)


class ESPCN(nn.Module):
    """高效亚像素卷积网络（直接输入低分辨率图像，末端 PixelShuffle 上采样 + 双三次残差）。"""

    def __init__(self, scale=2, num_channels=1):
        super().__init__()
        self.scale = scale
        self.conv1 = nn.Conv2d(num_channels, 64, kernel_size=5, padding=2)
        self.conv2 = nn.Conv2d(64, 32, kernel_size=3, padding=1)
        self.conv3 = nn.Conv2d(32, num_channels * (scale ** 2), kernel_size=3, padding=1)
        self.pixel_shuffle = nn.PixelShuffle(scale)
        self.act = nn.ReLU(inplace=True)

    def forward(self, x):
        base = F.interpolate(x, scale_factor=self.scale, mode="bicubic", align_corners=False)
        feat = self.act(self.conv1(x))
        feat = self.act(self.conv2(feat))
        sub = self.pixel_shuffle(self.conv3(feat))
        return base + sub


def build_model(name, scale=2, num_channels=1):
    """根据模型名称构建对应的网络实例。"""
    key = name.lower()
    if key == "srcnn":
        return SRCNN(num_channels=num_channels)
    if key == "res_srcnn":
        return ResSRCNN(num_channels=num_channels)
    if key == "espcn":
        return ESPCN(scale=scale, num_channels=num_channels)
    raise ValueError(f"未知模型名称: {name}")
