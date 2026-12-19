% 任务4：读取 bass.wav、drums.wav、guitar.wav，查看矩阵大小、通道数、时长和采样频率
clear; clc;

files = {'bass.wav', 'drums.wav', 'guitar.wav'};

figure('Name', '任务4：三个音频文件信息与波形');
for i = 1:length(files)
    [y, fs] = audioread(files{i});
    [n_samples, n_ch] = size(y);
    dur = n_samples / fs;

    fprintf('%-10s | 矩阵大小: %d x %d | 通道数: %d | 时长: %.2f s | 采样率: %d Hz\n', ...
            files{i}, n_samples, n_ch, n_ch, dur, fs);

    t = (0:n_samples-1) / fs;
    subplot(3, 1, i);
    plot(t, y); grid on;
    xlim([0 dur]); ylim([-1 1]);
    xlabel('时间 (s)'); ylabel('幅度');
    title(sprintf('%s（矩阵 %d×%d，通道 %d，时长 %.2f s，fs = %d Hz）', ...
          files{i}, n_samples, n_ch, n_ch, dur, fs));
end
