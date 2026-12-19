% 任务6：对裁剪出的三段 0~5 s 音频进行组合合成，并绘制四段波形
clear; clc;

t1 = 0; t2 = 5;
[y_bass, fs] = audioread('bass.wav');
y_drums  = audioread('drums.wav');
y_guitar = audioread('guitar.wav');

n1 = round(t1 * fs) + 1;
n2 = round(t2 * fs);

bass_clip   = y_bass(n1:n2, :);
drums_clip  = y_drums(n1:n2, :);
guitar_clip = y_guitar(n1:n2, :);

% 三段对齐相加，超过 [-1, 1] 时做峰值归一化防止削顶失真
y_sum = bass_clip + drums_clip + guitar_clip;
peak_raw = max(abs(y_sum(:)));
if peak_raw > 1
    y_mix = y_sum / peak_raw * 0.98;
else
    y_mix = y_sum;
end

audiowrite('mixed_0_5s.wav', y_mix, fs);
fprintf('直接相加峰值：%.4f；归一化后峰值：%.4f，已保存 mixed_0_5s.wav（%d 点，%.2f s）\n', ...
        peak_raw, max(abs(y_mix(:))), length(y_mix), length(y_mix)/fs);
sound(y_mix, fs);
pause(length(y_mix)/fs + 0.2);

t = (0:length(y_mix)-1) / fs;
figure('Name', '任务6：三段音频与合成波形对比');
subplot(2, 2, 1); plot(t, bass_clip); grid on; xlim([0 5]); ylim([-1 1]);
xlabel('时间 (s)'); ylabel('幅度'); title('bass.wav（0~5 s）');

subplot(2, 2, 2); plot(t, drums_clip); grid on; xlim([0 5]); ylim([-1 1]);
xlabel('时间 (s)'); ylabel('幅度'); title('drums.wav（0~5 s）');

subplot(2, 2, 3); plot(t, guitar_clip); grid on; xlim([0 5]); ylim([-1 1]);
xlabel('时间 (s)'); ylabel('幅度'); title('guitar.wav（0~5 s）');

subplot(2, 2, 4); plot(t, y_mix, 'r'); grid on; xlim([0 5]); ylim([-1 1]);
xlabel('时间 (s)'); ylabel('幅度'); title('合成后音频 mixed\_0\_5s.wav');
