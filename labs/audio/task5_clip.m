% 任务5：对三个音乐矩阵进行裁剪（截取 0~5 s）
clear; clc;

files = {'bass.wav', 'drums.wav', 'guitar.wav'};
% 注：三个素材音频总长均为 10 s，故本次截取 0~5 s；若素材长于 20 s，将 t1, t2 改为 10, 20 即可
t1 = 0;
t2 = 5;

figure('Name', '任务5：三个音频 0~5 秒裁剪结果');
for i = 1:length(files)
    [y, fs] = audioread(files{i});
    n1 = round(t1 * fs) + 1;
    n2 = round(t2 * fs);
    y_clip = y(n1:n2, :);

    fprintf('%-10s 裁剪 [%g, %g] s -> 下标 %d:%d，矩阵 %d x %d，时长 %.2f s\n', ...
            files{i}, t1, t2, n1, n2, size(y_clip,1), size(y_clip,2), size(y_clip,1)/fs);

    t_clip = (n1-1 : n2-1) / fs;
    subplot(3, 1, i);
    plot(t_clip, y_clip); grid on;
    xlim([t1 t2]); ylim([-1 1]);
    xlabel('时间 (s)'); ylabel('幅度');
    title(sprintf('%s 裁剪片段（0~5 s，%d 个采样点）', files{i}, size(y_clip,1)));
end
