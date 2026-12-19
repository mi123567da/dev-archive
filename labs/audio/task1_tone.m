% 任务1：产生单一频率音频矩阵，改变频率、响度和持续时间进行对比
clear; clc;
fs = 44100;             % CD 采样频率 44.1 kHz

% 1. 基准音：440 Hz，振幅 0.5，时长 1 s
f0 = 440; A0 = 0.5; T0 = 1;
t0 = 0 : 1/fs : T0 - 1/fs;
y0 = A0 * sin(2 * pi * f0 * t0);
fprintf('基准音矩阵大小：%d x %d，采样率：%d Hz\n', size(y0,1), size(y0,2), fs);

% 2. 改变频率：220 Hz / 440 Hz / 880 Hz
freqs = [220, 440, 880];
yf = cell(1, 3);
for i = 1:3
    yf{i} = A0 * sin(2 * pi * freqs(i) * t0);
    sound(yf{i}, fs);
    pause(T0 + 0.2);
end

% 3. 改变响度（振幅）：0.2 / 0.5 / 1.0
amps = [0.2, 0.5, 1.0];
ya = cell(1, 3);
for i = 1:3
    ya{i} = amps(i) * sin(2 * pi * f0 * t0);
    sound(ya{i}, fs);
    pause(T0 + 0.2);
end

% 4. 改变持续时间：0.5 s / 1 s / 2 s
durs = [0.5, 1, 2];
n_samples = zeros(1, 3);
for i = 1:3
    ti = 0 : 1/fs : durs(i) - 1/fs;
    yt = A0 * sin(2 * pi * f0 * ti);
    n_samples(i) = length(yt);
    fprintf('时长 %.1f s -> 采样点数：%d\n', durs(i), n_samples(i));
    sound(yt, fs);
    pause(durs(i) + 0.2);
end

% 5. 绘图对比
figure('Name', '任务1：单一频率音频对比');
subplot(2, 2, 1);
n20 = round(0.02 * fs);
plot(t0(1:n20)*1000, yf{1}(1:n20), t0(1:n20)*1000, yf{2}(1:n20), t0(1:n20)*1000, yf{3}(1:n20));
grid on; xlabel('时间 (ms)'); ylabel('幅度');
title('改变频率对比（前 20 ms）');
legend('220 Hz', '440 Hz', '880 Hz');

subplot(2, 2, 2);
n10 = round(0.01 * fs);
plot(t0(1:n10)*1000, ya{1}(1:n10), t0(1:n10)*1000, ya{2}(1:n10), t0(1:n10)*1000, ya{3}(1:n10));
grid on; xlabel('时间 (ms)'); ylabel('幅度'); ylim([-1.1 1.1]);
title('改变响度对比（前 10 ms）');
legend('A = 0.2', 'A = 0.5', 'A = 1.0');

subplot(2, 2, 3);
bar(n_samples, 0.5); grid on;
set(gca, 'XTickLabel', {'0.5 s', '1 s', '2 s'});
ax = gca; ax.YAxis.Exponent = 0;
ylim([0 max(n_samples)*1.18]);
for i = 1:3
    text(i, n_samples(i), num2str(n_samples(i)), 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
end
xlabel('持续时间'); ylabel('采样点数');
title('改变时长对应的采样点数');

subplot(2, 2, 4);
Nfft = 2^nextpow2(length(y0));
Y = abs(fft(y0, Nfft)) / length(y0) * 2;
f_axis = (0:Nfft-1) * fs / Nfft;
idx = f_axis <= 1500;
plot(f_axis(idx), Y(idx), 'LineWidth', 1.2); grid on;
xlabel('频率 (Hz)'); ylabel('幅度');
title('基准音 440 Hz 频谱图');
