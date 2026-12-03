AS = as
LD = ld
ASFLAGS = --64

TARGET = my_cat
SRCS = my_cat.s
OBJS = $(SRCS:.s=.o)

all: $(TARGET)

$(TARGET): $(OBJS)
	$(LD) $(OBJS) -o $(TARGET)

%.o: %.s
	$(AS) $(ASFLAGS) $< -o $@

test: $(TARGET)
	@echo "--- Test 1: Multiple files ---"
	./$(TARGET) Makefile Makefile
	@echo "--- Test 2: Line numbers (-n) ---"
	./$(TARGET) -n Makefile
	@echo "--- Test 3: Stdin pipe ---"
	printf "first line\nsecond line\n" | ./$(TARGET) -n
	@echo "--- Test 4: Missing file error on stderr ---"
	-./$(TARGET) does_not_exist.txt

clean:
	rm -f $(OBJS) $(TARGET)

.PHONY: all test clean
