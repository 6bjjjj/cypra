# error: the attributes of an object cannot be changed through its __dict__
class Conf:
    path = "/tmp"
    def __init__(self, more: dict[str, str]) -> None:
        self.path = "a"
        self.__dict__.update(more)
print(Conf({"path": "/x"}).path)
