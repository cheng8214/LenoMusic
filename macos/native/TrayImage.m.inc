// SDL owns the status item and its menu. AppKit resolves the two PNG scales
// from Contents/Resources and tints the mask for the current menu bar.
static NSImage *LenoTrayImage(NSImage *surface)
{
    NSImage *image = [NSImage imageNamed:@"LenoMusicTemplate"];
    if (!image) {
        // The standalone Leno VM has no bundle. Copy before SDL frees its pixels.
        image = [[NSImage alloc] initWithData:surface.TIFFRepresentation];
    }
    image.size = NSMakeSize(18, 18);
    image.template = YES;
    if (SDL_getenv("LENO_VERIFY_TRAY")) {
        fprintf(stderr, "[tray] template=%d size=%.0fx%.0fpt", (int)image.isTemplate,
                image.size.width, image.size.height);
        for (NSImageRep *rep in image.representations) {
            fprintf(stderr, " %ldx%ld", (long)rep.pixelsWide, (long)rep.pixelsHigh);
        }
        fprintf(stderr, "\n");
    }
    return image;
}
