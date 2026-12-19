% 任务3：按固定电话 DTMF 双音多频按键频率合成号码拨号音并保存为 wav
clear; clc;

phone = char('0' + mod(0:10, 10));      % 覆盖 0~9 全部数字键的 11 位示例号码
fs = 44100;
t_key = 0.12;               % 单键发音 0.12 s
t_gap = 0.06;               % 按键间隔 0.06 s
n_key = round(t_key * fs);
n_gap = round(t_gap * fs);
n_fade = round(0.005 * fs); % 首尾 5 ms 淡入淡出，消除杂音

% ITU-T 标准 DTMF 键位与频率表
f_low  = [697, 770, 852, 941];
f_high = [1209, 1336, 1477, 1633];
keys = ['1','2','3','A';
        '4','5','6','B';
        '7','8','9','C';
        '*','0','#','D'];

t_one = (0:n_key-1)' / fs;
env = ones(n_key, 1);
env(1:n_fade) = linspace(0, 1, n_fade);
env(end-n_fade+1:end) = linspace(1, 0, n_fade);

y_all = [];
for i = 1:length(phone)
    [r, c] = find(keys == phone(i), 1);
    tone = 0.4 * (sin(2*pi*f_low(r)*t_one) + sin(2*pi*f_high(c)*t_one)) .* env;
    y_all = [y_all; tone; zeros(n_gap, 1)]; %#ok<AGROW>
end

audiowrite('phone_dtmf.wav', y_all, fs);
fprintf('号码 %s 拨号音已保存为 phone_dtmf.wav，共 %d 点（%.2f s）\n', ...
        phone, length(y_all), length(y_all)/fs);
sound(y_all, fs);
pause(length(y_all)/fs + 0.2);

% 绘图：完整波形与首键频谱
figure('Name', '任务3：DTMF 拨号按键音');
subplot(2, 1, 1);
t_all = (0:length(y_all)-1) / fs;
plot(t_all, y_all); grid on;
xlim([0 t_all(end)]); ylim([-1.05 1.15]);
for i = 1:length(phone)
    tc = ((i-1)*(n_key + n_gap) + n_key/2) / fs;
    text(tc, 0.96, phone(i), 'HorizontalAlignment', 'center', 'FontWeight', 'bold');
end
xlabel('时间 (s)'); ylabel('幅度');
title(sprintf('号码 %s 的 DTMF 按键音完整波形（总长 %.2f s）', phone, t_all(end)));

subplot(2, 1, 2);
seg1 = y_all(1:n_key);
Nfft = 2^nextpow2(length(seg1) * 4);
Y1 = abs(fft(seg1, Nfft)) / length(seg1) * 2;
f_ax = (0:Nfft-1) * fs / Nfft;
sel = f_ax <= 2000;
plot(f_ax(sel), Y1(sel), 'r', 'LineWidth', 1.2); grid on; hold on;
xline(941, '--k'); xline(1336, '--k');
text(955, max(Y1(sel))*0.88, '941 Hz');
text(1350, max(Y1(sel))*0.78, '1336 Hz');
xlabel('频率 (Hz)'); ylabel('幅度');
title(sprintf('首位按键 "%s" 的频谱（低频 941 Hz + 高频 1336 Hz）', phone(1)));
