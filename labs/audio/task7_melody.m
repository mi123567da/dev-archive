% 任务7：根据十二平均律合成《小星星》旋律并保存为 wav 文件
clear; clc;

fs = 44100;
beat = 0.5;                 % 每拍 0.5 s（120 BPM）
gap = 0.02;                 % 音符之间 0.02 s 短静音，让吐字清晰
n_note = round(beat * fs);
n_gap  = round(gap * fs);
n_fade = round(0.015 * fs); % 15 ms 淡入淡出包络，消除切换爆音

% C 大调各音相对标准音 A4(440 Hz) 的半音偏移量
semi_map = struct('C', -9, 'D', -7, 'E', -5, 'F', -4, 'G', -2, 'A', 0);
melody = 'CCGGAAGFFEEDDCGGFFEEDGGFFEEDCCGGAAGFFEEDDC';

t_note = (0:n_note-1)' / fs;
env = ones(n_note, 1);
env(1:n_fade) = linspace(0, 1, n_fade);
env(end-n_fade+1:end) = linspace(1, 0, n_fade);

y_melody = [];
f_seq = zeros(1, length(melody));
for i = 1:length(melody)
    n = semi_map.(melody(i));
    f = 440 * 2^(n / 12);   % 十二平均律公式
    f_seq(i) = f;
    tone = 0.5 * (sin(2*pi*f*t_note) + 0.25 * sin(2*pi*2*f*t_note)) .* env;
    y_melody = [y_melody; tone; zeros(n_gap, 1)]; %#ok<AGROW>
end

audiowrite('melody.wav', y_melody, fs);
fprintf('旋律合成完成（%d 个音符），已保存 melody.wav，共 %d 点（%.2f s）\n', ...
        length(melody), length(y_melody), length(y_melody)/fs);
sound(y_melody, fs);
pause(length(y_melody)/fs + 0.2);

figure('Name', '任务7：十二平均律《小星星》旋律');
subplot(2, 1, 1);
t_all = (0:length(y_melody)-1) / fs;
plot(t_all, y_melody); grid on; xlim([0 t_all(end)]); ylim([-0.8 0.8]);
xlabel('时间 (s)'); ylabel('幅度');
title(sprintf('《小星星》旋律波形（%d 个音符，总长 %.2f s）', length(melody), t_all(end)));

subplot(2, 1, 2);
stairs(1:length(f_seq), f_seq, 'LineWidth', 1.5); grid on;
xlim([1 length(f_seq)]); ylim([240 480]);
xlabel('音符序号'); ylabel('基频 (Hz)');
title('各音符十二平均律基频变化阶梯图');
