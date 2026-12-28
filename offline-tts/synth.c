#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include "sherpa-onnx/c-api/c-api.h"

// Run in the model directory. Keep one session warm across paragraphs.
int main(void) {
    SherpaOnnxOfflineTtsConfig config = {0};
    config.model.kokoro.model = "model.int8.onnx";
    config.model.kokoro.voices = "voices.bin";
    config.model.kokoro.tokens = "tokens.txt";
    config.model.kokoro.lexicon = "lexicon-us-en.txt,lexicon-zh.txt";
    config.rule_fsts = "phone-zh.fst,date-zh.fst,number-zh.fst";
    config.model.num_threads = 3;
    config.model.provider = "cpu";
    config.max_num_sentences = 1;
    const SherpaOnnxOfflineTts *tts = SherpaOnnxCreateOfflineTts(&config);
    if (!tts) return 1;

    int rate = SherpaOnnxOfflineTtsSampleRate(tts);
    int voices = SherpaOnnxOfflineTtsNumSpeakers(tts);
    printf("%d %d\n", rate, voices);
    fflush(stdout);

    // Each input line is "speaker speed text". Reply with the byte count
    // followed by signed 16-bit mono PCM, little-endian on Android ARM64.
    char *line = NULL;
    size_t capacity = 0;
    ssize_t length;
    while ((length = getline(&line, &capacity, stdin)) > 0) {
        if (line[length - 1] == '\n') line[length - 1] = 0;
        SherpaOnnxGenerationConfig options = {0};
        options.silence_scale = 0.8f;
        int offset = 0;
        if (sscanf(line, "%d %f %n", &options.sid, &options.speed, &offset) != 2 ||
            !line[offset] || options.sid < 0 || options.sid >= voices ||
            !(options.speed >= 0.5f && options.speed <= 2.0f)) break;
        const SherpaOnnxGeneratedAudio *audio =
            SherpaOnnxOfflineTtsGenerateWithConfig(tts, line + offset, &options, NULL, NULL);
        if (!audio) break;
        if (audio->sample_rate != rate || audio->n <= 0) {
            printf("0\n");
        } else {
            printf("%zu\n", audio->n * sizeof(int16_t));
            int16_t pcm[4096];
            for (int i = 0; i < audio->n; i += 4096) {
                int count = audio->n - i;
                if (count > 4096) count = 4096;
                for (int j = 0; j < count; j++) {
                    float x = fminf(1.0f, fmaxf(-1.0f, audio->samples[i + j]));
                    pcm[j] = (int16_t)lrintf(x * 32767.0f);
                }
                fwrite(pcm, sizeof(int16_t), count, stdout);
            }
        }
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        if (fflush(stdout) != 0) break;
    }
    free(line);
    SherpaOnnxDestroyOfflineTts(tts);
    return 0;
}
