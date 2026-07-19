# Makefile for the submarine simulation game
all:
	odin build src -out:big_ears_from_the_deep.exe -o:speed -custom-attribute:contextless

clean:
	rm -f big_ears_from_the_deep.exe

run:
	./big_ears_from_the_deep.exe
