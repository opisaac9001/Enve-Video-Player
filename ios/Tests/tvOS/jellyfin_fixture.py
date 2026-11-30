import os
from pathlib import Path
import json
import io
import math
import time
from functools import lru_cache
from urllib.parse import parse_qs, urlparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


SUMMARY = (
    "An astronomer returns to a quiet coastal town to finish her father's map of the northern sky. "
    "When a forgotten signal begins to repeat, she joins a lighthouse keeper on a journey across the islands. "
    "Each night reveals another piece of a story the town has kept hidden for decades. "
    "Their search takes them through winter storms, empty observatories, and a landscape transformed by the aurora. "
    "What begins as a scientific puzzle becomes a story about home, memory, and the people we choose to trust. "
    "The last observation changes the meaning of every one that came before it. "
    "Every journey leaves a different trace on the people who make it. "
) * 3 + "The final light returns to the harbor."
MOVIE_NAMES = ["Northern Lights", "The Long Way Home", "A Quiet Horizon", "Midnight Harbor", "The Last Observatory", "Across the Islands"]


def movie(index):
    return {
        'Id': f'movie-{index}', 'Name': MOVIE_NAMES[index - 1] if index <= len(MOVIE_NAMES) else f"Related Film {index}", 'Type': 'Movie',
        'Overview': SUMMARY, 'ProductionYear': 2024, 'OfficialRating': 'PG-13',
        'CommunityRating': 8.4, 'RunTimeTicks': 68_400_000_000,
        'Genres': ['Adventure', 'Drama', 'Science Fiction'],
        'ImageTags': {'Primary': 'fixture'}, 'BackdropImageTags': ['fixture'],
        'People': [{'Id': str(i), 'Name': name, 'Type': 'Actor', 'Role': role}
                   for i, (name, role) in enumerate([('Maya Ellis', 'Anna'), ('Theo Rowan', 'Elias'), ('Lena Vale', 'Sofia'), ('Alex North', 'Martin')])],
        'UserData': {'Played': False, 'PlaybackPositionTicks': 0},
        'MediaSources': [{'Id': f'source-{index}', 'Name': '4K HEVC', 'Container': 'mkv',
                          'VideoType': 'VideoFile', 'Size': 12_000_000_000, 'Bitrate': 18_000_000,
                          'MediaStreams': [{'Type': 'Video', 'Index': 0, 'Codec': 'hevc', 'Height': 2160},
                                           {'Type': 'Audio', 'Index': 1, 'Codec': 'eac3', 'Language': 'eng',
                                            'DisplayTitle': 'English — Dolby Digital Plus 5.1', 'IsDefault': True}]}]
    }


def episode(season, number):
    return {'Id': f'episode-{season}-{number}', 'Name': ['First Light', 'The Signal', 'Beyond the Coast'][number - 1] if number <= 3 else f'Episode {number}',
            'Type': 'Episode', 'Overview': SUMMARY, 'IndexNumber': number, 'ParentIndexNumber': season,
            'SeriesId': 'show-1', 'SeriesName': 'Coastlines', 'SeasonId': f'season-{season}',
            'SeasonName': f'Season {season}', 'RunTimeTicks': 27_000_000_000,
            'ImageTags': {'Primary': 'fixture'}, 'BackdropImageTags': ['fixture'],
            'UserData': {'Played': number == 1, 'PlayCount': 1 if number == 1 else 0, 'PlaybackPositionTicks': 0}}


def show():
    return {'Id': 'show-1', 'Name': 'Coastlines', 'Type': 'Series', 'Overview': SUMMARY,
            'ProductionYear': 2025, 'Genres': ['Documentary', 'Adventure'], 'ChildCount': 2,
            'RecursiveItemCount': 6, 'UserData': {'Played': False, 'UnplayedItemCount': 4},
            'ImageTags': {'Primary': 'fixture'}, 'BackdropImageTags': ['fixture']}


@lru_cache(maxsize=32)
def artwork(item_id, backdrop):
    from PIL import Image, ImageDraw
    width, height = (960, 540) if backdrop else (480, 720)
    palettes = [(20, 84, 103), (119, 64, 38), (58, 67, 116), (42, 91, 77)]
    base = palettes[sum(item_id.encode()) % len(palettes)]
    image = Image.new('RGB', (width, height))
    draw = ImageDraw.Draw(image)
    for y in range(height):
        shade = 0.35 + 0.65 * (1 - y / height)
        draw.line((0, y, width, y), fill=tuple(int(channel * shade) for channel in base))
    sun_x, sun_y, radius = width * 0.76, height * 0.29, height * 0.10
    draw.ellipse((sun_x - radius, sun_y - radius, sun_x + radius, sun_y + radius), fill=(237, 203, 143))
    for level in range(3):
        points = [(0, height)]
        for x in range(0, width + 1, 8):
            y = int(height * (0.54 + level * 0.13) + math.sin(x / width * 9 + level * 2) * height * 0.08)
            points.append((x, y))
        points.append((width, height))
        draw.polygon(points, fill=(11 + level * 3, 26 + level * 4, 35 + level * 5))
    buffer = io.BytesIO()
    image.save(buffer, format='PNG')
    return buffer.getvalue()


class JellyfinFixture(BaseHTTPRequestHandler):
    config = {'catalog': False, 'resume': False, 'fail_libraries': False, 'long_seasons': False, 'many_episodes': False, 'related': False}
    image_requests = {}

    def log_message(self, *_):
        pass

    def respond(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))) or '{}')
        if self.path == '/fixture/config':
            type(self).config.update(body)
            self.respond(200, type(self).config)
        elif self.path == '/Users/AuthenticateByName':
            if body == {'Username': 'fixture', 'Pw': ''}:
                self.respond(200, {'AccessToken': 'fixture-token', 'User': {'Id': 'fixture-user'}})
            else:
                self.respond(401, {})
        else:
            self.respond(404, {})

    def do_GET(self):
        path = urlparse(self.path).path
        query = parse_qs(urlparse(self.path).query)
        if path.startswith('/fixture/hls/'):
            name = path.rsplit('/', 1)[1]
            if name.endswith('.ts') and name.removeprefix('tone').removesuffix('.ts').isdigit():
                index = int(name.removeprefix('tone').removesuffix('.ts'))
                while index >= 8 and self.config.get('hold_playback', False):
                    time.sleep(0.1)
            elif name != 'tone.m3u8':
                self.respond(404, {})
                return
            data = (Path(os.environ['ENVE_PLAYBACK_FIXTURES']) / 'hls' / name).read_bytes()
            self.send_response(200)
            self.send_header('Content-Type', 'application/vnd.apple.mpegurl' if name.endswith('.m3u8') else 'video/mp2t')
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if path in ('/fixture/tone.mp4', '/fixture/tone.mkv'):
            data = (Path(os.environ['ENVE_PLAYBACK_FIXTURES']) / path.rsplit('/', 1)[1]).read_bytes()
            start, end = 0, len(data) - 1
            requested_range = self.headers.get('Range')
            if requested_range:
                first, last = requested_range.removeprefix('bytes=').split('-', 1)
                start = int(first or 0)
                end = min(end, int(last)) if last else end
            self.send_response(206 if requested_range else 200)
            self.send_header('Content-Type', 'video/mp4' if path.endswith('.mp4') else 'video/x-matroska')
            self.send_header('Accept-Ranges', 'bytes')
            self.send_header('Content-Length', str(end - start + 1))
            if requested_range:
                self.send_header('Content-Range', f'bytes {start}-{end}/{len(data)}')
            self.end_headers()
            try:
                self.wfile.write(data[start:end + 1])
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if path == '/fixture/images':
            self.respond(200, type(self).image_requests)
            return
        if '/Images/' in path:
            type(self).image_requests[path] = type(self).image_requests.get(path, 0) + 1
            image = artwork(path.split('/')[2], path.endswith('/Backdrop'))
            self.send_response(200)
            self.send_header('Content-Type', 'image/png')
            self.send_header('Content-Length', str(len(image)))
            self.end_headers()
            self.wfile.write(image)
        elif path == '/QuickConnect/Enabled':
            self.respond(200, True)
        elif path == '/System/Info/Public':
            self.respond(200, {'ServerName': 'Fixture', 'Version': '12.0.0', 'Id': 'fixture-server'})
        elif 'Token="fixture-token"' not in self.headers.get('Authorization', ''):
            self.respond(401, {})
        elif path == '/Users/Me':
            self.respond(200, {'Id': 'fixture-user'})
        elif path == '/Users/fixture-user/Views':
            if self.config['fail_libraries']:
                self.respond(503, {})
            else:
                libraries = [{'Id': 'movies', 'Name': 'Movies', 'CollectionType': 'movies'},
                             {'Id': 'shows', 'Name': 'TV Shows', 'CollectionType': 'tvshows'}]
                self.respond(200, {'Items': libraries if self.config['catalog'] else []})
        elif not self.config['catalog']:
            self.respond(200, [] if '/Latest' in path else {'Items': []})
        elif path.endswith('/Resume'):
            items = [movie(1), movie(2)] if self.config['resume'] else []
            for index, item in enumerate(items):
                item['UserData'].update({'PlaybackPositionTicks': (index + 1) * 6_000_000_000,
                                         'LastPlayedDate': f'2026-10-2{5-index}T00:00:00.000Z'})
            self.respond(200, {'Items': items})
        elif path.endswith('/Latest'):
            self.respond(200, [movie(i) for i in range(1, 7)] + [show()])
        elif path == '/Shows/show-1/Seasons':
            self.respond(200, {'Items': [{'Id': f'season-{n}', 'Name': f'Season {n}', 'Type': 'Season',
                                         'IndexNumber': n, 'ChildCount': 3, 'ImageTags': {'Primary': 'fixture'},
                                         'UserData': {'UnplayedItemCount': 2}} for n in (range(1, 30) if self.config['long_seasons'] else (1, 2))]})
        elif path == '/Shows/show-1/Episodes':
            season = int(query.get('SeasonId', ['season-1'])[0].split('-')[-1])
            if season == 1:
                time.sleep(0.15)
            numbers = range(1, 25) if self.config['many_episodes'] and season == 1 else ((1,) if self.config['long_seasons'] and season == 29 else (1, 2, 3))
            self.respond(200, {'Items': [episode(season, n) for n in numbers]})
        elif path.startswith('/Users/fixture-user/Items/movie-'):
            self.respond(200, movie(int(path.split('-')[-1])))
        elif path.endswith('/Items/show-1'):
            self.respond(200, show())
        elif '/Similar' in path:
            self.respond(200, {'Items': [movie(i) for i in range(1, 19)] if self.config['related'] else []})
        elif '/MediaSegments' in path:
            self.respond(200, {'Items': []})
        elif path == '/Users/fixture-user/Items':
            parent = query.get('ParentId', [''])[0]
            items = [show()] if parent == 'shows' else [movie(i) for i in range(1, 7)]
            if query.get('IncludeItemTypes') == ['BoxSet']:
                items = []
            self.respond(200, {'Items': items, 'TotalRecordCount': len(items)})
        elif path == '/Genres':
            self.respond(200, {'Items': []})
        else:
            self.respond(200, {'Items': []})


if __name__ == '__main__':
    ThreadingHTTPServer(('127.0.0.1', 18096), JellyfinFixture).serve_forever()
