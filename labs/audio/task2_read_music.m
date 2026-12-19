% 任务2：读取音乐文件，查看数据矩阵、采样频率，并显示各通道波形
clear; clc;

filename = 'bass.wav';
[y, fs] = audioread(filename);
info = audioinfo(filename);

[n_samples, n_ch] = size(y);
dur = n_samples / fs;

fprintf('读取文件：%s\n', filename);
fprintf('数据矩阵大小：%d x %d\n', n_samples, n_ch);
fprintf('通道数：%d\n', n_ch);
fprintf('采样频率：%d Hz（audioinfo 验证：%d Hz）\n', fs, info.SampleRate);
fprintf('音频时长：%.2f s\n', dur);

t = (0:n_samples-1) / fs;

figure('Name', '任务2：读取音乐文件与波形显示');
subplot(2, 1, 1);
hold on; grid on;
for c = 1:n_ch
    plot(t, y(:, c));
end
xlim([0 dur]); ylim([-1 1]);
xlabel('时间 (s)'); ylabel('幅度');
title(sprintf('%s 完整波形（矩阵 %d×%d，通道数 %d，fs = %d Hz）', filename, n_samples, n_ch, n_ch, fs));
legend(arrayfun(@(c) sprintf('通道 %d', c), 1:n_ch, 'UniformOutput', false));

subplot(2, 1, 2);
hold on; grid on;
n_zoom = min(round(0.1 * fs), n_samples);
for c = 1:n_ch
    plot(t(1:n_zoom)*1000, y(1:n_zoom, c), 'LineWidth', 1.2);
end
xlim([0 100]); ylim([-0.6 0.6]);
xlabel('时间 (ms)'); ylabel('幅度');
title('前 0.1 s 局部放大波形');
