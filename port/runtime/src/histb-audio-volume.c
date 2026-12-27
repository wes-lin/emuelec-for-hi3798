/* histb-audio-volume: read/write the Hi3798MV200 AIAO ALSA Master volume.
 *
 * VolumeControl in EmulationStation only writes the ALSA mixer and never reads
 * it back.  The AIAO driver resets its software gain to 30 on every module
 * load, so a value chosen on the board is lost at reboot.  This helper drives
 * the standard ALSA mixer ("Master" -> "Master Playback Volume", 0..99) so the
 * launcher can restore the saved audio.volume setting, and can read the
 * current mixer value for diagnostics.
 *
 * Usage:
 *   histb-audio-volume get                 print 0..100 (percentage)
 *   histb-audio-volume set <0..100>        set percentage
 */
#include <alsa/asoundlib.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bool open_mixer(snd_mixer_t **handle, snd_mixer_elem_t **elem)
{
    snd_mixer_selem_id_t *sid;

    if (snd_mixer_open(handle, 0) < 0)
        return false;
    if (snd_mixer_attach(*handle, "default") < 0)
        goto fail;
    if (snd_mixer_selem_register(*handle, NULL, NULL) < 0)
        goto fail;
    if (snd_mixer_load(*handle) < 0)
        goto fail;

    snd_mixer_selem_id_alloca(&sid);
    snd_mixer_selem_id_set_index(sid, 0);
    snd_mixer_selem_id_set_name(sid, "Master");
    *elem = snd_mixer_find_selem(*handle, sid);
    if (*elem == NULL || !snd_mixer_selem_has_playback_volume(*elem)) {
        *elem = NULL;
        goto fail;
    }
    return true;

fail:
    snd_mixer_close(*handle);
    *handle = NULL;
    return false;
}

static long raw_to_percent(long raw, long min, long max)
{
    if (max <= min)
        return 0;
    return (raw - min) * 100 / (max - min);
}

static long percent_to_raw(int percent, long min, long max)
{
    if (percent < 0)
        percent = 0;
    if (percent > 100)
        percent = 100;
    return min + (long)percent * (max - min) / 100;
}

int main(int argc, char **argv)
{
    snd_mixer_t *handle = NULL;
    snd_mixer_elem_t *elem = NULL;
    long min, max, raw;

    if (argc < 2) {
        fprintf(stderr, "usage: histb-audio-volume get|set <0..100>\n");
        return 2;
    }
    if (!open_mixer(&handle, &elem)) {
        fprintf(stderr, "histb-audio-volume: no Master playback mixer\n");
        return 1;
    }
    if (snd_mixer_selem_get_playback_volume_range(elem, &min, &max) < 0) {
        snd_mixer_close(handle);
        return 1;
    }

    if (strcmp(argv[1], "get") == 0) {
        if (snd_mixer_selem_get_playback_volume(elem, SND_MIXER_SCHN_FRONT_LEFT, &raw) < 0) {
            snd_mixer_close(handle);
            return 1;
        }
        printf("%ld\n", raw_to_percent(raw, min, max));
    } else if (strcmp(argv[1], "set") == 0 && argc == 3) {
        char *end = NULL;
        long percent = strtol(argv[2], &end, 10);
        if (end == argv[2] || *end != '\0' || percent < 0 || percent > 100) {
            fprintf(stderr, "histb-audio-volume: invalid percentage: %s\n", argv[2]);
            snd_mixer_close(handle);
            return 2;
        }
        raw = percent_to_raw(percent, min, max);
        if (snd_mixer_selem_set_playback_volume(elem, SND_MIXER_SCHN_FRONT_LEFT, raw) < 0 ||
            snd_mixer_selem_set_playback_volume(elem, SND_MIXER_SCHN_FRONT_RIGHT, raw) < 0) {
            fprintf(stderr, "histb-audio-volume: failed to set mixer volume\n");
            snd_mixer_close(handle);
            return 1;
        }
    } else {
        fprintf(stderr, "usage: histb-audio-volume get|set <0..100>\n");
        snd_mixer_close(handle);
        return 2;
    }
    snd_mixer_close(handle);
    return 0;
}
