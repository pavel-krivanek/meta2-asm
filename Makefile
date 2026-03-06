CC = cc
CFLAGS = -no-pie -O2

all: mini-pascal-sample

meta2-asm: meta2-asm.S
	$(CC) $(CFLAGS) $< -o $@

mini-pascal-asm.S: meta2-asm mini-pascal-asm.txt
	./meta2-asm mini-pascal-asm.txt mini-pascal-asm.S

mini-pascal-asm: mini-pascal-asm.S
	$(CC) $(CFLAGS) $< -o $@

mini-pascal-sample.S: mini-pascal-asm mini-pascal-sample.pas
	./mini-pascal-asm mini-pascal-sample.pas mini-pascal-sample.S

mini-pascal-sample: mini-pascal-sample.S
	$(CC) $(CFLAGS) $< -o $@

clean:
	rm -f meta2-asm mini-pascal-asm mini-pascal-sample \
	      mini-pascal-asm.S mini-pascal-sample.S