"""Encode a complete phone take with optional captions and check the delivered clocks."""
import json
from pathlib import Path
import subprocess
import sys
import wave


def stamp(tick):
    seconds, ms = divmod(round(tick/48), 1000)
    mins, sec = divmod(seconds, 60)
    return f'{mins//60:02}:{mins%60:02}:{sec:02},{ms:03}'


def encode(folder, target):
    video = folder/"film"
    score = json.loads((Path(__file__).resolve().parents[2]/"evidence/office/gate-voices/reading.json").read_text())
    total = score["frames"]
    frames = sorted(video.glob("*.ppm"))
    if len(frames) != total or any(int(f.stem) != int(frames[0].stem)+i for i,f in enumerate(frames)):
        raise ValueError("This exporter requires a complete call")
    capture = json.loads((video/"final.json").read_text())
    if capture["fps"] != [24,1]:
        raise ValueError("The office edit is scored at 24 fps")
    with wave.open(str(folder/"mix.wav")) as wav:
        assert (wav.getnframes(),wav.getframerate(),wav.getnchannels()) == (total*2000,48000,2)
    subs = folder/"call.srt"
    with subs.open("w") as out:
        for i,line in enumerate(score["lines"],1):
            start = line["start"]+line["windows"][0][2]
            stop = min(line["start"]+line["samples"]+4800,
                       line["start"]+line["windows"][-1][3]+10800)
            text = line["text"]
            if line["role"]=="corin":
                text = f'<i>{text}</i>'
            print(i, f'{stamp(start)} --> {stamp(stop)}', text, "", sep="\n", file=out)
    subprocess.run(["ffmpeg","-n","-v","error","-xerror","-framerate","24","-start_number",str(int(frames[0].stem)),
                    "-i",video/"%04d.ppm","-i",folder/"mix.wav","-i",subs,"-map","0:v","-map","1:a","-map","2:s",
                    "-vf","scale=out_color_matrix=bt709,format=yuv420p","-colorspace","bt709","-color_trc","bt709",
                    "-color_primaries","bt709","-c:v","libx264","-threads","8","-crf","11",
                    "-c:a","aac","-b:a","256k","-c:s","mov_text","-disposition:s:0","0",
                    "-metadata:s:s:0","language=eng","-metadata:s:a:0","language=eng","-movflags","+faststart",target],check=True)
    info = json.loads(subprocess.check_output(["ffprobe","-v","error","-count_frames","-show_entries",
        "stream=codec_type,width,height,nb_read_frames,duration,sample_rate,channels,r_frame_rate","-of","json",target]))
    v,a,sub = info["streams"]
    assert (int(v["nb_read_frames"]),v["r_frame_rate"],v["width"],v["height"]) == (total,"24/1",capture["width"],capture["height"])
    assert a["sample_rate"]=="48000" and a["channels"]==2 and sub["codec_type"]=="subtitle"
    assert abs(float(v["duration"])-total/24)<.00001 and abs(float(a["duration"])-total/24)<.001
    print(json.dumps(info,indent=2))


if __name__=="__main__":
    encode(Path(sys.argv[1]),Path(sys.argv[2]))
